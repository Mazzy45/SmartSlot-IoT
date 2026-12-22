/*
  SmartSlot — IoT Smart Parking Guidance & Automated Access Control (code name: parkguide)
  CPC357 Project | Board: Cytron Maker Feather AIoT S3 (ESP32-S3)

  Local control (sensors, LEDs, OLED, barrier) runs without Wi-Fi.
  MQTT is used only to report status/events and to receive operator commands.

  Libraries (Arduino Library Manager):
    - PubSubClient        (Nick O'Leary)
    - ArduinoJson         (Benoit Blanchon, v7)
    - Adafruit SSD1306    (+ Adafruit GFX, installed as dependency)
    - ESP32Servo          (Kevin Harrington)
  Board: esp32 by Espressif -> "Cytron Maker Feather AIoT S3"

  Copy secrets_example.h to secrets.h and fill in your values.
*/

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <ESP32Servo.h>
#include "secrets.h"

// ---------------- Pins (match wiring diagram) ----------------
const uint8_t BAY_PIN[4]  = {4, 5, 6, 7};      // A1, A2, B1, B2 (IR OUT)
const uint8_t LED_PIN[4]  = {14, 21, 47, 48};  // green = bay free (right-hand header)
const uint8_t ARRIVAL_PIN   = 8;                // IR before gate
const uint8_t CLEARANCE_PIN = 9;                // IR after gate
const uint8_t SERVO_PIN     = 18;
const uint8_t SDA_PIN = 42, SCL_PIN = 41;
const uint8_t RESET_BTN_PIN = 3;                // onboard user button (verify on your board)

const char* BAY_NAME[4] = {"A1", "A2", "B1", "B2"};

// ---------------- Tunables ----------------
const bool     IR_ACTIVE_LOW      = true;   // FC-51: OUT=LOW when object detected
const uint16_t DEBOUNCE_MS        = 200;
const uint8_t  GATE_CLOSED_DEG    = 0;
const uint8_t  GATE_OPEN_DEG      = 90;
const uint32_t PASS_TIMEOUT_MS    = 20000;  // car must pass gate within this
const uint32_t PARK_ALERT_MS      = 60000;  // alert if not parked (reservation kept)
const uint32_t HEARTBEAT_MS       = 10000;
const uint32_t NET_RETRY_MS       = 5000;

// ---------------- MQTT topics ----------------
const char* T_STATUS = "parkguide/status";   // retained snapshot
const char* T_EVENT  = "parkguide/events";   // entry / parked / left / rejected / fault
const char* T_CMD    = "parkguide/cmd";      // {"cmd":"reset"} | {"cmd":"open"} | {"cmd":"close"}
const char* T_CONFIG = "parkguide/config";   // retained: {"guidance":true|false} (experiment switch)

// ---------------- Debounced input ----------------
struct DebouncedInput {
  uint8_t pin; bool stable = false; bool raw = false; uint32_t changedAt = 0;
  void begin(uint8_t p) { pin = p; pinMode(pin, INPUT); stable = raw = read(); }
  bool read() { bool v = digitalRead(pin); return IR_ACTIVE_LOW ? !v : v; }
  // returns true if stable state changed
  bool update(uint32_t now) {
    bool r = read();
    if (r != raw) { raw = r; changedAt = now; }
    if (raw != stable && now - changedAt >= DEBOUNCE_MS) { stable = raw; return true; }
    return false;
  }
};

DebouncedInput bay[4], arrival, clearance;

// ---------------- State ----------------
enum GateState { IDLE, WAIT_PASS, WAIT_PARK, FAULT, EXIT_PASS };
const char* STATE_NAME[] = {"IDLE", "WAIT_PASS", "WAIT_PARK", "FAULT", "EXIT_PASS"};
// Face moods for the OLED sign. Declared here, before any function, because the
// Arduino IDE auto-generates function prototypes at the top of the sketch.
enum Mood { NORMAL, HAPPY, SAD, SHOCKED };

GateState state = IDLE;
bool gateOpen = false;
bool arrivalArmed = true;      // re-armed only after arrival sensor clears
bool clearanceArmed = true;    // same for the clearance sensor (exit direction)
bool exitSeen = false;         // exiting car reached the arrival (outside) sensor
bool passSeen = false;         // clearance sensor saw the car
uint8_t reserved = 0;          // 0 or 1 (single-car admission cycle)
char assignedZone = '-';       // 'A' / 'B' while a car is in transit
char lastTieZone = 'B';        // alternate on ties
bool snapshot[4];              // bay occupancy when car was admitted
uint32_t stateSince = 0;
uint32_t occupiedSince[4] = {0, 0, 0, 0};
uint32_t entries = 0;
uint32_t exits = 0;
bool parkAlertSent = false;
uint32_t greetUntil = 0;       // show the greeting face until this time
String faultMsg = "";

Servo gate;
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;
// Networking runs in its own task on core 0 so a slow/failed MQTT connect
// never blocks sensor reading or barrier control (loop() runs on core 1).
WiFiClient net;
PubSubClient mqtt(net);
struct OutMsg { char topic[24]; char payload[384]; bool retain; };
QueueHandle_t outQ;
volatile bool wifiUp = false, mqttUp = false, needStatus = false;
volatile int rssi = 0;
volatile uint8_t pendingCmd = 0;   // 1=reset 2=open 3=close
volatile bool guidanceOn = true;   // false = baseline run: OLED shows free count only, no direction
uint32_t lastHeartbeat = 0;
bool statusDirty = true;

// ---------------- Helpers ----------------
uint8_t freeInZone(char z) {
  uint8_t s = (z == 'A') ? 0 : 2, n = 0;
  for (uint8_t i = s; i < s + 2; i++) if (!bay[i].stable) n++;
  return n;
}
uint8_t totalFree() { return freeInZone('A') + freeInZone('B'); }
int admissionCapacity() { return (int)totalFree() - reserved; }

// A car waiting at the arrival sensor that has not been admitted yet (previous car still in transit)
bool carWaiting() { return arrival.stable && arrivalArmed && state != IDLE && state != EXIT_PASS; }

// Free bays in a zone that are still open to a NEW car (the in-transit car's bay is excluded)
uint8_t freeForNextInZone(char z) {
  int n = freeInZone(z) - ((reserved && assignedZone == z) ? 1 : 0);
  return n > 0 ? n : 0;
}

// What the next car in the queue can actually get: free bays - reserved - car already waiting
uint8_t freeForNext() {
  int n = (int)totalFree() - reserved - (carWaiting() ? 1 : 0);
  return n > 0 ? n : 0;
}

char chooseZone() {
  uint8_t a = freeInZone('A'), b = freeInZone('B');
  if (a == 0 && b == 0) return '-';
  if (a > b) return 'A';
  if (b > a) return 'B';
  lastTieZone = (lastTieZone == 'A') ? 'B' : 'A';   // tie -> alternate
  return lastTieZone;
}

// Zone shown on the sign: assigned zone while in transit, otherwise best zone
// Zone for the car currently passing the gate (its assigned zone)
char transitZone() {
  if (assignedZone != '-' && freeInZone(assignedZone) > 0) return assignedZone;
  uint8_t a = freeInZone('A'), b = freeInZone('B');
  if (a == 0 && b == 0) return '-';
  return (a >= b) ? 'A' : 'B';
}

// Zone for the NEXT car: only bays that are not already reserved
char recommendedZone() {
  if (freeForNext() == 0) return '-';
  uint8_t a = freeForNextInZone('A'), b = freeForNextInZone('B');
  if (a == 0 && b == 0) return '-';
  if (a != b) return (a > b) ? 'A' : 'B';
  return (lastTieZone == 'A') ? 'B' : 'A';   // tie: the zone chooseZone() will give next
}

void setGate(bool open) {
  if (gateOpen == open) return;
  gateOpen = open;
  gate.write(open ? GATE_OPEN_DEG : GATE_CLOSED_DEG);
  statusDirty = true;
}

void enterState(GateState s) {
  state = s; stateSince = millis(); statusDirty = true;
  Serial.printf("[STATE] %s\n", STATE_NAME[s]);
}

void enqueue(const char* topic, JsonDocument& d, bool retain) {
  OutMsg m;
  strlcpy(m.topic, topic, sizeof(m.topic));
  serializeJson(d, m.payload, sizeof(m.payload));
  m.retain = retain;
  xQueueSend(outQ, &m, 0);   // never blocks control loop; drops if queue full
}

void publishEvent(const char* type, const char* detail = nullptr, long value = -1) {
  Serial.printf("[EVENT] %s %s %ld\n", type, detail ? detail : "", value);
  JsonDocument d;
  d["event"] = type;
  if (detail) d["detail"] = detail;
  if (value >= 0) d["value"] = value;
  d["uptime_s"] = millis() / 1000;
  enqueue(T_EVENT, d, false);
}

void publishStatus() {
  statusDirty = false; lastHeartbeat = millis();
  if (!mqttUp) return;          // only the latest snapshot matters; resent on reconnect
  JsonDocument d;
  for (uint8_t i = 0; i < 4; i++) d[BAY_NAME[i]] = bay[i].stable;   // true = occupied
  d["available"] = totalFree();
  d["zoneA_available"] = freeInZone('A');
  d["zoneB_available"] = freeInZone('B');
  d["reserved"] = reserved;
  d["available_next"] = freeForNext();      // what the next car in line can get
  d["car_waiting"] = carWaiting();
  char rz[2] = {recommendedZone(), 0};
  d["recommended_zone"] = (rz[0] == '-') ? "FULL" : rz;
  d["barrier"] = gateOpen ? "OPEN" : "CLOSED";
  d["state"] = STATE_NAME[state];
  d["entries"] = entries;
  d["exits"] = exits;
  d["guidance"] = (bool)guidanceOn;
  if (state == FAULT) d["fault"] = faultMsg.c_str();
  d["rssi"] = rssi;
  d["uptime_s"] = millis() / 1000;
  enqueue(T_STATUS, d, true);   // retained
}

void raiseFault(const char* msg) {
  faultMsg = msg;
  if (state != FAULT) enterState(FAULT);
  publishEvent("fault", msg);
}

// Operator reset: only closes the gate if both gate sensors are clear
void operatorReset() {
  if (arrival.stable || clearance.stable) {
    publishEvent("reset_blocked", "vehicle at gate");
    return;
  }
  setGate(false);
  reserved = 0; assignedZone = '-'; passSeen = false; exitSeen = false; parkAlertSent = false;
  faultMsg = "";
  enterState(IDLE);
  publishEvent("reset", "operator");
}

// ---------------- Display: face sign ----------------
// The sign is a face whose EYES ARE ARROWS: both point left = zone A, both right = zone B,
// pointing outward = either zone (guidance off). The zone letter sits on the same side.
// (enum Mood is declared near the top of the file, see "State")
const int EX1 = 44, EX2 = 84, EY = 30, ER = 10, MX = 64;

// Filled triangle eye pointing left (dir = -1) or right (dir = +1)
void arrowEye(int ex, int dir) {
  oled.fillTriangle(ex + dir * 10, EY, ex - dir * 8, EY - 9, ex - dir * 8, EY + 9, SSD1306_WHITE);
}

void drawEye(int ex, Mood mood, int look, bool blink) {
  if (mood == HAPPY) {                       // ^ ^ eyes: two top-half arcs
    oled.drawCircleHelper(ex, EY + 4, ER, 1 | 2, SSD1306_WHITE);
    oled.drawCircleHelper(ex, EY + 4, ER - 1, 1 | 2, SSD1306_WHITE);
    return;
  }
  if (blink && mood == NORMAL) {             // closed eye
    oled.fillRect(ex - ER, EY - 1, 2 * ER, 3, SSD1306_WHITE);
    return;
  }
  if (mood == SHOCKED) {                     // wide open, tiny pupil
    oled.drawCircle(ex, EY, ER, SSD1306_WHITE);
    oled.fillCircle(ex, EY, 2, SSD1306_WHITE);
    return;
  }
  if (mood == NORMAL) {                                               // arrow eyes
    arrowEye(ex, look != 0 ? look : (ex < MX ? -1 : 1));              // look 0 = point outward
    return;
  }
  oled.fillCircle(ex, EY, ER, SSD1306_WHITE);                         // SAD: round eyes
  oled.fillCircle(ex, EY + 3, 4, SSD1306_BLACK);                      // looking down
}

void drawFace(Mood mood, int look) {         // look: -1 left (A), 0 outward (either), +1 right (B)
  bool blink = (millis() % 4000) < 150;      // blink every 4 s
  drawEye(EX1, mood, look, blink);
  drawEye(EX2, mood, look, blink);
  if (mood == SAD) {                         // worried brows
    oled.drawLine(EX1 - 10, EY - 12, EX1 + 8, EY - 16, SSD1306_WHITE);
    oled.drawLine(EX2 - 8, EY - 16, EX2 + 10, EY - 12, SSD1306_WHITE);
  }
  if (mood == SAD)          oled.drawCircleHelper(MX, 51, 8, 1 | 2, SSD1306_WHITE);  // frown
  else if (mood == SHOCKED) oled.drawCircle(MX, 47, 3, SSD1306_WHITE);              // "o"
  else                      oled.drawCircleHelper(MX, 44, 8, 4 | 8, SSD1306_WHITE); // smile
}

void drawZoneLetter(char z) {
  oled.setTextSize(2);
  if (z == 'A') { oled.setCursor(2, 24);   oled.print("A"); }
  if (z == 'B') { oled.setCursor(114, 24); oled.print("B"); }
  oled.setTextSize(1);
}

int lookFor(char z) { return z == 'A' ? -1 : (z == 'B' ? 1 : 0); }

void updateDisplay() {
  if (!oledOk) return;
  static uint32_t last = 0;
  if (millis() - last < 100) return;
  last = millis();

  oled.clearDisplay();
  oled.setTextColor(SSD1306_WHITE);
  oled.setTextSize(1);
  oled.setCursor(0, 0);
  oled.printf("NEXT CAR: %u FREE", freeForNext());   // for drivers queuing at the entrance

  const char* bottom = nullptr;
  if (state == FAULT) {
    drawFace(SHOCKED, 0);
    bottom = "ATTEND: gate fault";
  } else if (state == EXIT_PASS) {
    drawFace(HAPPY, 0);                              // exiting car: say goodbye
    oled.setTextSize(2); oled.setCursor(2, 24); oled.print("BYE"); oled.setTextSize(1);
    bottom = "Thank you!";
  } else if (millis() < greetUntil) {
    drawFace(HAPPY, 0);                              // greeting as the car arrives
    oled.setTextSize(2); oled.setCursor(2, 24); oled.print("HI"); oled.setTextSize(1);
  } else if (state == WAIT_PASS && guidanceOn && transitZone() != '-') {
    char z = transitZone();                          // car 1 still under the sign: guide IT
    drawFace(NORMAL, lookFor(z));
    drawZoneLetter(z);
  } else if (freeForNext() == 0) {
    drawFace(SAD, 0);
    bottom = totalFree() > 0 ? "FULL: bay reserved" : "FULL: try elsewhere";
  } else if (!guidanceOn) {
    drawFace(NORMAL, 0);                             // baseline: eyes point outward = either zone
  } else {
    char z = recommendedZone();
    drawFace(NORMAL, lookFor(z));
    drawZoneLetter(z);
  }

  oled.setCursor(0, 56);
  if (bottom) oled.print(bottom);
  else oled.printf("%s %s %s", gateOpen ? "GATE:OPEN " : "GATE:SHUT ",
                   wifiUp ? "WiFi" : "----", mqttUp ? "MQTT" : "----");
  oled.display();
}

void updateLeds() {
  for (uint8_t i = 0; i < 4; i++) digitalWrite(LED_PIN[i], bay[i].stable ? LOW : HIGH);
}

// ---------------- Network task (core 0) ----------------
void onMqttMessage(char* topic, byte* payload, unsigned int len) {
  JsonDocument d;
  if (deserializeJson(d, payload, len)) return;
  if (!strcmp(topic, T_CONFIG)) {
    guidanceOn = d["guidance"] | true;
    needStatus = true;
    return;
  }
  const char* cmd = d["cmd"] | "";
  if (!strcmp(cmd, "reset")) pendingCmd = 1;     // executed by loop() on core 1
  else if (!strcmp(cmd, "open"))  pendingCmd = 2;
  else if (!strcmp(cmd, "close")) pendingCmd = 3;
}

void networkTask(void*) {
  uint32_t lastTry = 0;
  OutMsg m;
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMqttMessage);
  mqtt.setBufferSize(512);

  for (;;) {
    wifiUp = (WiFi.status() == WL_CONNECTED);
    if (wifiUp) rssi = WiFi.RSSI();

    if (!wifiUp) {
      mqttUp = false;
      if (millis() - lastTry > NET_RETRY_MS) { lastTry = millis(); WiFi.disconnect(); WiFi.begin(WIFI_SSID, WIFI_PASS); }
    } else if (!mqtt.connected()) {
      mqttUp = false;
      if (millis() - lastTry > NET_RETRY_MS) {
        lastTry = millis();
        String id = "parkguide-" + String((uint32_t)ESP.getEfuseMac(), HEX);
        if (mqtt.connect(id.c_str(), MQTT_USER, MQTT_PASS, T_STATUS, 0, true, "{\"state\":\"OFFLINE\"}")) {
          mqtt.subscribe(T_CMD);
          mqtt.subscribe(T_CONFIG);
          mqttUp = true; needStatus = true;
          Serial.println("[NET] MQTT connected");
        }
      }
    } else {
      mqttUp = true;
      mqtt.loop();
      // Drain queued messages (events buffered during short outages are sent now)
      while (xQueueReceive(outQ, &m, 0) == pdTRUE)
        mqtt.publish(m.topic, (const uint8_t*)m.payload, strlen(m.payload), m.retain);
    }
    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

void handleCommands() {
  uint8_t c = pendingCmd;
  if (!c) return;
  pendingCmd = 0;
  if (c == 1) operatorReset();
  else if (c == 2) { setGate(true); publishEvent("manual", "open"); }
  else if (c == 3) {
    if (!arrival.stable && !clearance.stable) { setGate(false); publishEvent("manual", "close"); }
    else publishEvent("manual_blocked", "vehicle at gate");
  }
}

// ---------------- Control logic ----------------
void handleBayChanges(uint32_t now) {
  for (uint8_t i = 0; i < 4; i++) {
    if (!bay[i].update(now)) continue;
    statusDirty = true;
    if (bay[i].stable) {
      occupiedSince[i] = now;
      publishEvent("occupied", BAY_NAME[i]);
    } else {
      long dur = occupiedSince[i] ? (now - occupiedSince[i]) / 1000 : -1;
      publishEvent("vacated", BAY_NAME[i], dur);   // value = parking duration (s)
      occupiedSince[i] = 0;
    }
  }
}

void runStateMachine(uint32_t now) {
  bool arrChanged = arrival.update(now);
  bool clrChanged = clearance.update(now);
  if (arrChanged || clrChanged) statusDirty = true;

  if (!arrival.stable) arrivalArmed = true;   // re-arm once the vehicle leaves the detection zone
  if (!clearance.stable) clearanceArmed = true;

  switch (state) {
    case IDLE:
      if (arrival.stable && arrivalArmed) {
        arrivalArmed = false;
        if (admissionCapacity() > 0) {
          assignedZone = chooseZone();
          for (uint8_t i = 0; i < 4; i++) snapshot[i] = bay[i].stable;
          reserved = 1; passSeen = false; parkAlertSent = false;
          setGate(true);
          char z[2] = {assignedZone, 0};
          publishEvent("admitted", z);
          greetUntil = millis() + 1500;           // greet the arriving car
          enterState(WAIT_PASS);
        } else {
          publishEvent("rejected_full");
        }
      } else if (clearance.stable && clearanceArmed && !arrival.stable) {
        // Car reaches the gate from INSIDE first -> it is leaving
        clearanceArmed = false;
        exitSeen = false;
        setGate(true);
        publishEvent("exit_open");
        enterState(EXIT_PASS);
      }
      break;

    case EXIT_PASS:
      if (arrival.stable) exitSeen = true;              // car has reached the outside sensor
      if (exitSeen && !arrival.stable && !clearance.stable) {
        setGate(false);                                 // car fully out, gate area clear
        exits++;
        publishEvent("exit", nullptr, exits);
        enterState(IDLE);
      } else if (now - stateSince > PASS_TIMEOUT_MS) {
        raiseFault("exit: vehicle stopped or reversed");   // gate stays open (safe)
      }
      break;

    case WAIT_PASS:
      if (clearance.stable) passSeen = true;
      if (passSeen && !clearance.stable && !arrival.stable) {
        setGate(false);                 // car fully past the arm, entrance clear
        entries++;
        publishEvent("entry", nullptr, entries);
        enterState(WAIT_PARK);
      } else if (now - stateSince > PASS_TIMEOUT_MS) {
        raiseFault("no passage: vehicle stopped or reversed");   // gate stays open (safe)
      }
      break;

    case WAIT_PARK: {
      // Release reservation when a bay that was free at admission becomes occupied
      for (uint8_t i = 0; i < 4; i++) {
        if (!snapshot[i] && bay[i].stable) {
          reserved = 0; assignedZone = '-';
          publishEvent("parked", BAY_NAME[i], (now - stateSince) / 1000);  // value = search time (s)
          enterState(IDLE);
          break;
        }
      }
      if (state == WAIT_PARK && !parkAlertSent && now - stateSince > PARK_ALERT_MS) {
        parkAlertSent = true;
        publishEvent("park_alert", "vehicle not parked yet");   // reservation kept, no timeout release
      }
      break;
    }

    case FAULT:
      // Hold safe state: gate stays as-is, no new admissions. Clear via button or MQTT {"cmd":"reset"}.
      break;
  }
}

// ---------------- Setup / loop ----------------
void setup() {
  Serial.begin(115200);
  delay(300);

  for (uint8_t i = 0; i < 4; i++) {
    bay[i].begin(BAY_PIN[i]);
    pinMode(LED_PIN[i], OUTPUT);
    if (bay[i].stable) occupiedSince[i] = millis();
  }
  arrival.begin(ARRIVAL_PIN);
  clearance.begin(CLEARANCE_PIN);
  pinMode(RESET_BTN_PIN, INPUT_PULLUP);

  gate.setPeriodHertz(50);
  gate.attach(SERVO_PIN, 500, 2400);
  gate.write(GATE_CLOSED_DEG);

  Wire.begin(SDA_PIN, SCL_PIN);
  oledOk = oled.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  if (!oledOk) Serial.println("[OLED] not found at 0x3C (try 0x3D)");

  outQ = xQueueCreate(20, sizeof(OutMsg));
  xTaskCreatePinnedToCore(networkTask, "net", 8192, nullptr, 1, nullptr, 0);

  enterState(IDLE);
}

void loop() {
  uint32_t now = millis();

  handleBayChanges(now);
  runStateMachine(now);
  updateLeds();
  updateDisplay();

  // Operator reset button (active LOW), simple edge detect
  static bool lastBtn = HIGH;
  bool btn = digitalRead(RESET_BTN_PIN);
  if (lastBtn == HIGH && btn == LOW) operatorReset();
  lastBtn = btn;

  handleCommands();
  if (needStatus) { needStatus = false; statusDirty = true; }
  if (statusDirty || now - lastHeartbeat > HEARTBEAT_MS) publishStatus();
}
