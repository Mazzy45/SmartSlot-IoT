"""
ParkGuide device simulator — develop and test the cloud side without hardware.

Speaks exactly the same MQTT protocol as the ESP32 firmware (status / events / cmd / config).
All data it produces is marked "sim": true. Do NOT present simulated numbers as measured
results in the report — use them only to build and test the backend and dashboard.

Live mode (real time, publishes to the broker):
    python3 simulator.py --host <VM IP> --user parkguide --password <pw>
Seed mode (writes N hours of synthetic history straight into a *separate* dev database):
    python3 simulator.py --seed-hours 48 --db parkguide_dev
"""
import argparse
import os
import heapq
import json
import random
import time
from datetime import datetime, timedelta, timezone

BAYS = ["A1", "A2", "B1", "B2"]
ZONE = {"A": ["A1", "A2"], "B": ["B1", "B2"]}


class CarPark:
    """Minimal model of the physical car park + the firmware's guidance logic."""

    def __init__(self, arrival_mean_s=45, stay_mean_s=240, seed=None):
        self.rng = random.Random(seed)
        self.occ = {b: False for b in BAYS}
        self.occ_since = {}
        self.arrival_mean_s, self.stay_mean_s = arrival_mean_s, stay_mean_s
        self.guidance = True
        self.entries = 0
        self.reserved = 0
        self.barrier = "CLOSED"
        self.tie = "B"

    def free(self, z):
        return sum(1 for b in ZONE[z] if not self.occ[b])

    def recommended(self):
        a, b = self.free("A"), self.free("B")
        if a + b == 0:
            return "FULL"
        if a != b:
            return "A" if a > b else "B"
        self.tie = "A" if self.tie == "B" else "B"
        return self.tie

    def status(self):
        a, b = self.free("A"), self.free("B")
        return {**self.occ, "available": a + b, "available_next": max(0, a + b - self.reserved), "zoneA_available": a, "zoneB_available": b,
                "reserved": self.reserved, "recommended_zone": "FULL" if a + b == 0 else ("A" if a >= b else "B"),
                "barrier": self.barrier, "state": "IDLE" if not self.reserved else "WAIT_PARK",
                "entries": self.entries, "guidance": self.guidance, "rssi": -55, "sim": True}

    def search_time(self, zone_target):
        """Seconds from passing the gate to parking. Demo assumption, not a measurement:
        with guidance the driver goes straight to a zone with space; without it the driver
        picks a zone at random and may have to turn around."""
        if self.guidance:
            return self.rng.uniform(6, 10), zone_target
        pick = self.rng.choice(["A", "B"])
        if self.free(pick) > 0:
            return self.rng.uniform(8, 14), pick
        other = "B" if pick == "A" else "A"
        return self.rng.uniform(8, 14) + self.rng.uniform(10, 18), other


def run_timeline(park, start, duration_s, emit, rate_fn=lambda t: 1.0, wait=None):
    """Discrete-event simulation. emit(kind, payload, t) is called for every message.
    wait(t), if given, is called before each step (live mode sleeps until t)."""
    q, seq = [], 0

    def at(t, action, *args):
        nonlocal seq
        heapq.heappush(q, (t, seq, action, args))
        seq += 1

    def next_arrival(t):
        rate = max(0.05, rate_fn(t))
        at(t + timedelta(seconds=park.rng.expovariate(rate / park.arrival_mean_s)), "arrive")

    next_arrival(start)
    hb = start
    while hb < start + timedelta(seconds=duration_s):
        at(hb, "heartbeat")
        hb += timedelta(seconds=10)

    end = start + timedelta(seconds=duration_s)
    while q:
        t, _, action, args = heapq.heappop(q)
        if t > end:
            break
        if wait:
            wait(t)
        if action == "heartbeat":
            emit("status", park.status(), t)
        elif action in ("arrive", "retry"):
            if action == "arrive":
                next_arrival(t)
            if park.free("A") + park.free("B") == 0:
                emit("event", {"event": "rejected_full"}, t)
                continue
            if park.reserved:                          # previous car still in transit: queue
                at(t + timedelta(seconds=5), "retry")
                continue
            z = park.recommended()
            park.reserved, park.barrier = 1, "OPEN"
            emit("event", {"event": "admitted", "detail": z}, t)
            emit("status", park.status(), t)
            at(t + timedelta(seconds=3), "entry", z)
        elif action == "entry":
            park.entries += 1
            park.barrier = "CLOSED"
            emit("event", {"event": "entry", "value": park.entries}, t)
            emit("status", park.status(), t)
            secs, zone = park.search_time(args[0])
            at(t + timedelta(seconds=secs), "park", zone, secs)
        elif action == "park":
            zone, secs = args
            free = [b for b in ZONE[zone] if not park.occ[b]] or [b for b in BAYS if not park.occ[b]]
            if not free:
                park.reserved = 0
                continue
            bay = park.rng.choice(free)
            park.occ[bay], park.occ_since[bay], park.reserved = True, t, 0
            emit("event", {"event": "occupied", "detail": bay}, t)
            emit("event", {"event": "parked", "detail": bay, "value": round(secs)}, t)
            emit("status", park.status(), t)
            at(t + timedelta(seconds=park.rng.expovariate(1 / park.stay_mean_s)), "leave", bay)
        elif action == "leave":
            bay = args[0]
            dur = (t - park.occ_since.pop(bay)).total_seconds()
            park.occ[bay] = False
            emit("event", {"event": "vacated", "detail": bay, "value": round(dur)}, t)
            emit("status", park.status(), t)


def daily_rate(t):
    """Demand by hour (MYT): busy 8-10 am and 12-2 pm, quiet at night. Synthetic."""
    h = (t + timedelta(hours=8)).hour
    if 8 <= h < 10 or 12 <= h < 14:
        return 2.0
    if 7 <= h < 19:
        return 1.0
    return 0.15


def seed(args):
    import pymongo
    db = pymongo.MongoClient(args.mongo)[args.db]
    db.status.drop(); db.events.drop()
    park = CarPark(arrival_mean_s=240, stay_mean_s=1800, seed=42)
    start = datetime.now(timezone.utc) - timedelta(hours=args.seed_hours)
    st, ev = [], []
    flip = {"n": 0}

    def emit(kind, payload, t):
        doc = {**payload, "ts": t}
        if kind == "status":
            st.append(doc)
        else:
            flip["n"] += 1
            doc["mode"] = "guided" if park.guidance else "unguided"
            doc["sim"] = True
            ev.append(doc)
            if payload["event"] == "parked" and flip["n"] % 20 == 0:
                park.guidance = not park.guidance       # alternate experiment blocks

    run_timeline(park, start, args.seed_hours * 3600, emit, daily_rate)
    db.status.insert_many(st); db.events.insert_many(ev)
    db.status.create_index("ts"); db.events.create_index("ts")
    print(f"Seeded {len(st)} status and {len(ev)} event documents into '{args.db}'.")


def live(args):
    import paho.mqtt.client as mqtt
    park = CarPark(arrival_mean_s=args.arrival, stay_mean_s=args.stay)
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="parkguide-sim")
    if args.user:
        c.username_pw_set(args.user, args.password)
    c.will_set("parkguide/status", json.dumps({"state": "OFFLINE"}), retain=True)

    def on_message(_c, _u, msg):
        data = json.loads(msg.payload)
        if msg.topic == "parkguide/config":
            park.guidance = bool(data.get("guidance", True))
            print(f"[sim] guidance = {park.guidance}")
        elif msg.topic == "parkguide/cmd":
            print(f"[sim] command: {data}")

    c.on_message = on_message
    c.connect(args.host, args.port, 60)
    c.subscribe([("parkguide/config", 1), ("parkguide/cmd", 1)])
    c.loop_start()

    def wait(t):                                   # run in real time
        delay = (t - datetime.now(timezone.utc)).total_seconds()
        if delay > 0:
            time.sleep(delay)

    def emit(kind, payload, t):
        topic = "parkguide/status" if kind == "status" else "parkguide/events"
        c.publish(topic, json.dumps({**payload, "sim": True}), qos=1, retain=(kind == "status"))
        if kind == "event":
            print(f"[sim] {payload}")

    try:
        run_timeline(park, datetime.now(timezone.utc), args.minutes * 60, emit, wait=wait)
    except KeyboardInterrupt:
        # Behave like a power cut: drop the connection without a clean DISCONNECT,
        # so the broker publishes the Last Will ({"state":"OFFLINE"}).
        print("\n[sim] stopped: simulating power loss, Last Will will fire")
        os._exit(0)
    c.loop_stop()
    c.disconnect()


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--host", default="localhost")
    p.add_argument("--port", type=int, default=1883)
    p.add_argument("--user")
    p.add_argument("--password")
    p.add_argument("--minutes", type=int, default=60, help="live mode: how long to run")
    p.add_argument("--arrival", type=float, default=45, help="mean seconds between arrivals")
    p.add_argument("--stay", type=float, default=240, help="mean parking duration (s)")
    p.add_argument("--seed-hours", type=int, help="seed mode: hours of history to generate")
    p.add_argument("--mongo", default="mongodb://localhost:27017/")
    p.add_argument("--db", default="parkguide_dev")
    a = p.parse_args()
    seed(a) if a.seed_hours else live(a)
