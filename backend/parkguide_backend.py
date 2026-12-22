"""
ParkGuide backend: MQTT ingestion -> MongoDB -> FastAPI REST API + analytics.
Run on the GCP VM:  python3 parkguide_backend.py
API:  http://<VM external IP>:8000/docs   (interactive API documentation)
"""
import json
import os
from datetime import datetime, timedelta, timezone

import paho.mqtt.client as mqtt
import pymongo
import uvicorn
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

import analytics as an

# ---------------- Configuration (override with environment variables) ----------------
MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017/")
DB_NAME = os.getenv("DB_NAME", "parkguide")
MQTT_HOST = os.getenv("MQTT_HOST", "localhost")      # broker runs on the same VM
MQTT_PORT = int(os.getenv("MQTT_PORT", "1883"))
MQTT_USER = os.getenv("MQTT_USER", "backend")
MQTT_PASS = os.getenv("MQTT_PASS", "change-me")
API_PORT = int(os.getenv("API_PORT", "8000"))

T_STATUS, T_EVENT, T_CMD, T_CONFIG = ("parkguide/status", "parkguide/events",
                                      "parkguide/cmd", "parkguide/config")

# ---------------- MongoDB ----------------
if os.getenv("USE_MONGOMOCK"):                      # for local testing without MongoDB
    import mongomock
    mongo = mongomock.MongoClient()
else:
    mongo = pymongo.MongoClient(MONGO_URI)
db = mongo[DB_NAME]
status_col, events_col, config_col = db["status"], db["events"], db["config"]
status_col.create_index([("ts", pymongo.ASCENDING)])
events_col.create_index([("ts", pymongo.ASCENDING)])
events_col.create_index([("event", pymongo.ASCENDING), ("ts", pymongo.ASCENDING)])


def now_utc():
    return datetime.now(timezone.utc)


def as_utc(d):
    """MongoDB returns naive datetimes (UTC); make them timezone-aware."""
    if isinstance(d, dict) and isinstance(d.get("ts"), datetime) and d["ts"].tzinfo is None:
        d["ts"] = d["ts"].replace(tzinfo=timezone.utc)
    return d


def current_mode():
    cfg = config_col.find_one({"_id": "experiment"})
    return "guided" if (cfg is None or cfg.get("guidance", True)) else "unguided"


# ---------------- MQTT ingestion ----------------
client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="parkguide-backend")
client.username_pw_set(MQTT_USER, MQTT_PASS)


def on_connect(c, userdata, flags, reason_code, properties):
    if reason_code == 0:
        print("MQTT connected")
        c.subscribe([(T_STATUS, 1), (T_EVENT, 1)])
    else:
        print(f"MQTT connect failed: {reason_code}")


def on_message(c, userdata, msg):
    try:
        data = json.loads(msg.payload.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        print(f"Ignored non-JSON message on {msg.topic}")
        return
    if not isinstance(data, dict):
        return
    data["ts"] = now_utc()                         # server timestamp (device has no RTC)
    if msg.topic == T_STATUS:
        if data.get("state") == "OFFLINE":         # Last Will message from the broker
            events_col.insert_one({"ts": data["ts"], "event": "offline", "mode": current_mode()})
        status_col.insert_one(data)
    elif msg.topic == T_EVENT:
        data["mode"] = current_mode()              # tag events for the guided/unguided experiment
        events_col.insert_one(data)


client.on_connect = on_connect
client.on_message = on_message

# ---------------- REST API ----------------
app = FastAPI(title="ParkGuide API", version="1.0")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


def clean(doc):
    doc = as_utc(dict(doc))
    doc.pop("_id", None)
    if isinstance(doc.get("ts"), datetime):
        doc["ts"] = doc["ts"].isoformat()
    return doc


def iso_points(points, key="t"):
    return [{**p, key: p[key].isoformat()} for p in points]


def latest_status():
    d = status_col.find_one({"A1": {"$exists": True}}, sort=[("ts", -1)])
    return as_utc(d) if d else None


def last_will_seen():
    """True if the newest status message is the broker's Last Will (device dropped)."""
    last_any = status_col.find_one(sort=[("ts", -1)])
    return last_any is not None and last_any.get("state") == "OFFLINE"


def status_window(minutes):
    since = now_utc() - timedelta(minutes=minutes)
    docs = [as_utc(d) for d in status_col.find({"ts": {"$gte": since}, "A1": {"$exists": True}},
                                               {"_id": 0})]
    # include the last state before the window so the series starts correctly
    prev = status_col.find_one({"ts": {"$lt": since}, "A1": {"$exists": True}},
                               {"_id": 0}, sort=[("ts", -1)])
    if prev:
        prev = as_utc(prev)
        prev["ts"] = since
        docs.insert(0, prev)
    return docs


def events_window(minutes, event=None):
    q = {"ts": {"$gte": now_utc() - timedelta(minutes=minutes)}}
    if event:
        q["event"] = event
    return [as_utc(d) for d in events_col.find(q, {"_id": 0}).sort("ts", 1)]


@app.get("/api/status")
def get_status():
    """Live snapshot + whether the device is online."""
    s = latest_status()
    if not s:
        return {"online": False, "status": None}
    age = (now_utc() - s["ts"]).total_seconds()
    return {"online": age < 30 and not last_will_seen(), "age_s": round(age, 1),
            "mode": current_mode(), "status": clean(s)}


@app.get("/api/occupancy")
def get_occupancy(minutes: int = 120, bucket_s: int = 60, alpha: float = 0.2):
    """Occupancy % per bucket, raw and EMA-smoothed (Lab 8 Section 3)."""
    series = an.occupancy_series(status_window(minutes), bucket_s, end=now_utc())
    smooth = an.ema([p["occupancy"] for p in series], alpha)
    return [{**p, "t": p["t"].isoformat(), "ema": s} for p, s in zip(series, smooth)]


@app.get("/api/forecast")
def get_forecast(horizon: int = 30):
    """Next `horizon` minutes of occupancy: Holt trend blended with the hourly profile."""
    recent = an.occupancy_series(status_window(180), 60, end=now_utc())
    profile = an.hourly_profile(an.occupancy_series(status_window(7 * 24 * 60), 300, end=now_utc()))
    f = an.forecast(recent, horizon, 60, profile, min_profile_samples=6)
    return {**f, "points": iso_points(f["points"])}


@app.get("/api/analytics")
def get_analytics(hours: int = 24):
    """KPIs, utilisation, durations, hourly profile and the guided vs unguided comparison."""
    now = now_utc()
    st = status_window(hours * 60)
    ev = events_window(hours * 60)
    series = an.occupancy_series(st, 300, end=now)
    profile = an.hourly_profile(series)
    peak = max((p for p in profile if p["occupancy"] is not None),
               key=lambda p: p["occupancy"], default=None)
    s = latest_status()
    return {
        "window_hours": hours,
        "kpis": {
            "available_now": s["available"] if s else None,
            "occupancy_now": an.occupancy_pct(s) if s else None,
            "entries": sum(1 for e in ev if e.get("event") == "entry"),
            "rejected_full": sum(1 for e in ev if e.get("event") == "rejected_full"),
            "avg_occupancy": round(sum(p["occupancy"] for p in series) / len(series), 1) if series else None,
            "peak_hour": peak["hour"] if peak else None,
        },
        "utilisation": an.bay_utilisation(st, now),
        "durations": an.durations(ev),
        "hourly_profile": profile,
        "search_time": an.search_time_comparison(          # real runs only, never simulated
            events_col.find({"event": "parked", "sim": {"$ne": True}}, {"_id": 0})),
    }


@app.get("/api/events")
def get_events(limit: int = 50):
    return [clean(e) for e in events_col.find().sort("ts", -1).limit(limit)]


@app.get("/api/alerts")
def get_alerts():
    now = now_utc()
    recent = an.occupancy_series(status_window(180), 60, end=now)
    f = an.forecast(recent, 30)
    latest = latest_status()
    if latest and last_will_seen():
        latest = {**latest, "state": "OFFLINE"}
    return an.detect_alerts(latest, events_window(24 * 60), now, forecast_info=f)


class Command(BaseModel):
    cmd: str


@app.post("/api/command")
def post_command(c: Command):
    """Operator control from the dashboard: reset | open | close."""
    if c.cmd not in ("reset", "open", "close"):
        raise HTTPException(400, "cmd must be reset, open or close")
    client.publish(T_CMD, json.dumps({"cmd": c.cmd}), qos=1)
    events_col.insert_one({"ts": now_utc(), "event": "operator_cmd", "detail": c.cmd,
                           "mode": current_mode()})
    return {"sent": c.cmd}


class Experiment(BaseModel):
    guidance: bool


@app.get("/api/experiment")
def get_experiment():
    return {"guidance": current_mode() == "guided"}


@app.post("/api/experiment")
def set_experiment(e: Experiment):
    """Switch guidance on/off. Retained, so the device picks it up after a reconnect."""
    config_col.update_one({"_id": "experiment"}, {"$set": {"guidance": e.guidance}}, upsert=True)
    client.publish(T_CONFIG, json.dumps({"guidance": e.guidance}), qos=1, retain=True)
    return {"guidance": e.guidance}


if __name__ == "__main__":
    try:
        client.connect(MQTT_HOST, MQTT_PORT, 60)
        client.loop_start()                        # MQTT runs in a background thread
        uvicorn.run(app, host="0.0.0.0", port=API_PORT)
    except KeyboardInterrupt:
        print("\nStopped by user.")
    finally:
        client.loop_stop()
        client.disconnect()
        mongo.close()
