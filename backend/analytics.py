"""
ParkGuide analytics & intelligence (pure Python, no extra packages).

Every function takes plain lists of MongoDB documents (dicts) and returns
JSON-ready dicts/lists, so it can be unit-tested without a database.

Status document  : {"ts": datetime(UTC), "A1": bool, "A2": bool, "B1": bool, "B2": bool,
                    "available": int, "state": str, "barrier": str, ...}
Event document   : {"ts": datetime(UTC), "event": str, "detail": str|None,
                    "value": int|None, "mode": "guided"|"unguided"}
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from statistics import mean, median

BAYS = ["A1", "A2", "B1", "B2"]
ZONES = {"A": ["A1", "A2"], "B": ["B1", "B2"]}
MYT = timezone(timedelta(hours=8))          # Malaysia time for hour-of-day analysis


# ---------------------------------------------------------------------------
# 1. Occupancy time series (resampled to fixed buckets)
# ---------------------------------------------------------------------------
def occupancy_pct(doc: dict) -> float:
    occupied = sum(1 for b in BAYS if doc.get(b))
    return 100.0 * occupied / len(BAYS)


def occupancy_series(status_docs: list[dict], bucket_s: int = 60,
                     start: datetime | None = None, end: datetime | None = None) -> list[dict]:
    """Resample irregular status messages into fixed buckets.
    The value of a bucket = the last known state at the bucket end (forward fill),
    so gaps between heartbeats do not distort the curve."""
    docs = [d for d in status_docs if all(b in d for b in BAYS)]
    if not docs:
        return []
    docs.sort(key=lambda d: d["ts"])
    start = start or docs[0]["ts"]
    end = end or docs[-1]["ts"]
    step = timedelta(seconds=bucket_s)
    out, i, last = [], 0, None
    t = start + step
    while t <= end + step:
        while i < len(docs) and docs[i]["ts"] <= t:
            last = docs[i]
            i += 1
        if last is not None:
            out.append({"t": t, "occupancy": occupancy_pct(last),
                        "available": len(BAYS) - sum(1 for b in BAYS if last.get(b))})
        t += step
    return out


# ---------------------------------------------------------------------------
# 2. Smoothing: Exponential Moving Average (Lab 8, Section 3)
# ---------------------------------------------------------------------------
def ema(values: list[float], alpha: float = 0.2) -> list[float]:
    out, prev = [], None
    for v in values:
        prev = v if prev is None else alpha * v + (1 - alpha) * prev
        out.append(round(prev, 2))
    return out


# ---------------------------------------------------------------------------
# 3. Forecast: Holt's linear (double exponential) smoothing
#    level_t = a*x_t + (1-a)*(level_{t-1} + trend_{t-1})
#    trend_t = b*(level_t - level_{t-1}) + (1-b)*trend_{t-1}
#    forecast_{t+h} = level_t + h*trend_t
# ---------------------------------------------------------------------------
def holt_forecast(values: list[float], horizon: int, alpha: float = 0.3,
                  beta: float = 0.1, lo: float = 0.0, hi: float = 100.0) -> list[float]:
    if not values:
        return []
    if len(values) == 1:
        return [round(min(hi, max(lo, values[0])), 2)] * horizon
    level, trend = values[0], values[1] - values[0]
    for x in values[1:]:
        prev_level = level
        level = alpha * x + (1 - alpha) * (level + trend)
        trend = beta * (level - prev_level) + (1 - beta) * trend
    return [round(min(hi, max(lo, level + h * trend)), 2) for h in range(1, horizon + 1)]


# ---------------------------------------------------------------------------
# 4. Seasonal profile: average occupancy for each hour of the day (MYT)
# ---------------------------------------------------------------------------
def hourly_profile(series: list[dict]) -> list[dict]:
    buckets: dict[int, list[float]] = {h: [] for h in range(24)}
    for p in series:
        buckets[p["t"].astimezone(MYT).hour].append(p["occupancy"])
    return [{"hour": h, "occupancy": round(mean(v), 1) if v else None, "samples": len(v)}
            for h, v in buckets.items()]


def forecast(series: list[dict], horizon_min: int = 30, bucket_s: int = 60,
             profile: list[dict] | None = None, min_profile_samples: int = 30) -> dict:
    """Blend the short-term trend (Holt) with the long-term habit (hourly profile).
    weight of the profile grows with how far ahead we look: w = h / horizon * 0.5.
    Without enough history the forecast is pure Holt."""
    if not series:
        return {"points": [], "minutes_to_full": None, "method": "none"}
    values = [p["occupancy"] for p in series[-180:]]          # last 3 h of buckets
    smoothed = ema(values, 0.3)
    holt = holt_forecast(smoothed, horizon_min * 60 // bucket_s)
    prof = {p["hour"]: p for p in (profile or [])}
    last_t = series[-1]["t"]
    points, used_profile = [], False
    for h, f in enumerate(holt, start=1):
        t = last_t + timedelta(seconds=h * bucket_s)
        hp = prof.get(t.astimezone(MYT).hour)
        if hp and hp["occupancy"] is not None and hp["samples"] >= min_profile_samples:
            w = 0.5 * h / len(holt)
            f = (1 - w) * f + w * hp["occupancy"]
            used_profile = True
        points.append({"t": t, "occupancy": round(f, 1)})
    to_full = next((i + 1 for i, p in enumerate(points) if p["occupancy"] >= 99.5), None)
    return {"points": points,
            "minutes_to_full": None if to_full is None else round(to_full * bucket_s / 60),
            "method": "holt+hourly-profile" if used_profile else "holt"}


# ---------------------------------------------------------------------------
# 5. Bay & zone utilisation (time-weighted) and parking duration
# ---------------------------------------------------------------------------
def bay_utilisation(status_docs: list[dict], end: datetime) -> dict:
    docs = sorted([d for d in status_docs if all(b in d for b in BAYS)], key=lambda d: d["ts"])
    occ = {b: 0.0 for b in BAYS}
    total = 0.0
    for cur, nxt in zip(docs, docs[1:] + [{"ts": end}]):
        dt = (nxt["ts"] - cur["ts"]).total_seconds()
        if dt <= 0:
            continue
        total += dt
        for b in BAYS:
            if cur.get(b):
                occ[b] += dt
    bays = {b: round(100 * occ[b] / total, 1) if total else 0.0 for b in BAYS}
    zones = {z: round(mean(bays[b] for b in bs), 1) for z, bs in ZONES.items()}
    return {"bays": bays, "zones": zones, "window_s": round(total)}


def durations(events: list[dict]) -> dict:
    per_bay = {b: [] for b in BAYS}
    for e in events:
        if e.get("event") == "vacated" and e.get("detail") in per_bay and (e.get("value") or -1) >= 0:
            per_bay[e["detail"]].append(e["value"])
    allv = [v for vs in per_bay.values() for v in vs]
    return {"sessions": {b: len(v) for b, v in per_bay.items()},
            "avg_duration_s": {b: round(mean(v)) if v else None for b, v in per_bay.items()},
            "overall_avg_duration_s": round(mean(allv)) if allv else None}


# ---------------------------------------------------------------------------
# 6. Experiment: search time with vs without guidance
# ---------------------------------------------------------------------------
def search_time_comparison(events: list[dict]) -> dict:
    groups = {"guided": [], "unguided": []}
    for e in events:
        if e.get("event") == "parked" and e.get("value") is not None:
            groups.setdefault(e.get("mode", "guided"), []).append(e["value"])
    res = {}
    for mode, v in groups.items():
        res[mode] = {"n": len(v), "mean_s": round(mean(v), 1) if v else None,
                     "median_s": round(median(v), 1) if v else None}
    g, u = res.get("guided", {}).get("mean_s"), res.get("unguided", {}).get("mean_s")
    res["reduction_pct"] = round(100 * (u - g) / u, 1) if g and u else None
    return res


# ---------------------------------------------------------------------------
# 7. Rule-based anomaly detection → alerts
# ---------------------------------------------------------------------------
def detect_alerts(latest: dict | None, recent_events: list[dict], now: datetime,
                  offline_after_s: int = 30, flap_window_s: int = 120, flap_count: int = 6,
                  overstay_s: int = 600, forecast_info: dict | None = None) -> list[dict]:
    alerts = []

    def add(level, code, msg):
        alerts.append({"level": level, "code": code, "message": msg})

    if latest is None:
        add("critical", "no_data", "No data received from the car park yet.")
        return alerts
    age = (now - latest["ts"]).total_seconds()
    if latest.get("state") == "OFFLINE" or age > offline_after_s:
        add("critical", "offline", f"Device offline: last message {int(age)} s ago.")
    if latest.get("state") == "FAULT":
        add("critical", "fault", f"Gate fault: {latest.get('fault', 'check the entrance')}.")

    # Sensor flapping: too many occupied/vacated toggles on one bay in a short window
    since = now - timedelta(seconds=flap_window_s)
    for b in BAYS:
        n = sum(1 for e in recent_events if e["ts"] >= since and e.get("detail") == b
                and e.get("event") in ("occupied", "vacated"))
        if n >= flap_count:
            add("warning", "flapping", f"Bay {b} sensor unstable ({n} changes in "
                                       f"{flap_window_s // 60} min). Check alignment.")

    # Overstay: bay occupied longer than the limit
    last_occ = {}
    for e in sorted(recent_events, key=lambda e: e["ts"]):
        if e.get("event") == "occupied":
            last_occ[e.get("detail")] = e["ts"]
        elif e.get("event") == "vacated":
            last_occ.pop(e.get("detail"), None)
    for b, t in last_occ.items():
        if latest.get(b) and (now - t).total_seconds() > overstay_s:
            add("info", "overstay", f"Bay {b} occupied for {int((now - t).total_seconds() // 60)} min.")

    # Demand signals
    rej = sum(1 for e in recent_events if e.get("event") == "rejected_full"
              and e["ts"] >= now - timedelta(minutes=15))
    if rej:
        add("warning", "demand", f"{rej} car(s) turned away in the last 15 min (car park full).")
    if any(e.get("event") == "park_alert" and e["ts"] >= now - timedelta(minutes=5) for e in recent_events):
        add("warning", "not_parked", "An admitted car has not parked within 60 s.")
    if forecast_info and forecast_info.get("minutes_to_full") is not None \
            and (latest.get("available") or 0) > 0:
        add("info", "forecast_full", f"Car park forecast to be full in about "
                                     f"{forecast_info['minutes_to_full']} min.")
    return alerts
