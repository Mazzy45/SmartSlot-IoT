# SmartSlot — IoT Smart Parking Guidance and Access Control (CPC357, SDG 11)

> Internal code name: `parkguide` (MQTT topics, service, database and Mosquitto user keep this name).

A 4-bay miniature car park that senses free bays, guides each arriving car to the emptier zone,
controls a barrier, and streams everything to a GCP VM for storage, analytics, forecasting and a
Flutter dashboard.

Key features
- Face sign (OLED) whose eyes are arrows pointing to the recommended zone; greets each car
- Queue-aware count: "free for next car" excludes the bay reserved for the car driving in,
  so a queuing driver sees FULL immediately and can go elsewhere
- Safe gate: opens only if a bay is free, closes only after the car has cleared it, FAULT if a car is stuck
- Edge control keeps working without Wi-Fi (networking runs on the second CPU core)
- Cloud analytics: occupancy, utilisation, durations, peak hour, cars turned away
- Intelligence: EMA smoothing, Holt forecast blended with the hourly profile, rule-based alerts,
  guided vs unguided search-time experiment

## Architecture
ESP32-S3 (Maker Feather AIoT S3) --MQTT--> Mosquitto (GCP VM) --> Python backend (ingestion + FastAPI + analytics)
<--> MongoDB; Flutter web dashboard <--REST--> FastAPI. Commands and the guidance switch flow back to the device.

## Repository
| Folder | Contents |
| --- | --- |
| `firmware/SmartSlot/` | ESP32 sketch (dual-core: control on core 1, networking on core 0), `secrets_example.h` |
| `backend/` | `parkguide_backend.py` (MQTT -> MongoDB + REST API), `analytics.py` (EMA, Holt forecast, hourly profile, utilisation, alerts, experiment), `simulator.py`, Mosquitto config + ACL, systemd unit |
| `dashboard/smartslot_web/lib/` | Flutter web app: Live tab and Analytics tab |
| `docs/` | Wiring diagram, OLED face states (+ preview script), photos, test results |

## Hardware
Maker Feather AIoT S3, 6x IR obstacle sensor (4 bays, arrival, clearance), SG90 servo, 0.96" SSD1306 OLED,
4x green LED + 220 ohm, breadboard, jumpers. See `docs/ParkGuide_Wiring_Diagram.png`.

## Setup (summary)
1. **Firmware:** Arduino IDE, board "Cytron Maker Feather AIoT S3"; libraries PubSubClient, ArduinoJson (v7),
   Adafruit SSD1306, ESP32Servo. Copy `secrets_example.h` to `secrets.h`, fill in, upload.
2. **VM:** Ubuntu on Compute Engine; firewall TCP 1883 and 8000.
   `sudo apt install -y mosquitto mosquitto-clients python3-paho-mqtt python3-pymongo python3-fastapi python3-uvicorn`
   + MongoDB Community Edition.
3. **Broker:** users `parkguide` and `backend` (`mosquitto_passwd`), `backend/mosquitto_acl` -> `/etc/mosquitto/acl`,
   `backend/mosquitto_parkguide.conf` -> `/etc/mosquitto/conf.d/parkguide.conf`, files owned by `mosquitto`.
4. **Backend:** `MQTT_USER=backend MQTT_PASS=... python3 backend/parkguide_backend.py` (or install `parkguide.service`).
   API docs at `http://<VM IP>:8000/docs`.
5. **Dashboard:** `flutter create --empty --platforms=web smartslot_web`, `flutter pub add http fl_chart`,
   copy `lib/`, set `apiBase` in `lib/api.dart`, `flutter run -d chrome --web-port=8080`.
6. **No hardware yet?** `python3 backend/simulator.py --host <VM IP> --user parkguide --password ...`

## Dependencies
- Firmware: esp32 board package (Espressif), PubSubClient, ArduinoJson 7, Adafruit SSD1306 + GFX, ESP32Servo
- Backend: Python 3, paho-mqtt >= 2.0, pymongo, fastapi, uvicorn (`backend/requirements.txt`); Mosquitto; MongoDB
- Dashboard: Flutter (web), http, fl_chart

## Links
- Demo video: <add YouTube link>
