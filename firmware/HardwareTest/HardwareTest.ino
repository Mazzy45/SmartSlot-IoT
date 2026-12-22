/*
  ParkGuide - all-in-one hardware test (no Wi-Fi, no cloud)
  Board: Cytron Maker Feather AIoT S3
  Libraries: Adafruit SSD1306 (+ GFX), ESP32Servo

  At start-up: OLED shows "TEST", each LED blinks in turn, servo opens and closes once.
  Then, live:
    - Serial Monitor (115200) prints every sensor: CAR or -
    - Bay LED is ON when its bay is FREE
    - Servo opens while a car is on the arrival OR clearance sensor
    - OLED shows all six sensors
*/
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <ESP32Servo.h>

const uint8_t IR_PIN[6]  = {4, 5, 6, 7, 8, 9};            // A1, A2, B1, B2, ARRIVAL, CLEAR
const char*   IR_NAME[6] = {"A1", "A2", "B1", "B2", "ARR", "CLR"};
const uint8_t LED_PIN[4] = {14, 21, 47, 48};              // LED A1, A2, B1, B2
const uint8_t SERVO_PIN = 18, SDA_PIN = 42, SCL_PIN = 41;
const bool IR_ACTIVE_LOW = true;                          // FC-51: LOW = car detected

Servo gate;
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;

bool car(uint8_t i) {
  bool v = digitalRead(IR_PIN[i]);
  return IR_ACTIVE_LOW ? !v : v;
}

void setup() {
  Serial.begin(115200);
  delay(500);
  Serial.println("\n=== ParkGuide hardware test ===");

  for (uint8_t i = 0; i < 6; i++) pinMode(IR_PIN[i], INPUT);
  for (uint8_t i = 0; i < 4; i++) pinMode(LED_PIN[i], OUTPUT);

  Wire.begin(SDA_PIN, SCL_PIN);
  oledOk = oled.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  Serial.println(oledOk ? "OLED: OK (0x3C)" : "OLED: NOT FOUND - check wiring, or try 0x3D");
  if (oledOk) {
    oled.clearDisplay(); oled.setTextColor(SSD1306_WHITE);
    oled.setTextSize(3); oled.setCursor(22, 20); oled.print("TEST"); oled.display();
  }

  Serial.println("LEDs: blinking A1, A2, B1, B2 in turn...");
  for (uint8_t i = 0; i < 4; i++) {
    digitalWrite(LED_PIN[i], HIGH); delay(400); digitalWrite(LED_PIN[i], LOW);
  }

  Serial.println("Servo: open -> close...");
  gate.setPeriodHertz(50);
  gate.attach(SERVO_PIN, 500, 2400);
  gate.write(0);  delay(600);
  gate.write(90); delay(800);
  gate.write(0);  delay(600);
  Serial.println("Start-up test done. Now move a toy car in front of each sensor.\n");
}

void loop() {
  bool c[6];
  for (uint8_t i = 0; i < 6; i++) c[i] = car(i);

  // LEDs: on = bay free
  for (uint8_t i = 0; i < 4; i++) digitalWrite(LED_PIN[i], c[i] ? LOW : HIGH);

  // Servo: open while a car is at the gate
  gate.write((c[4] || c[5]) ? 90 : 0);

  // Serial
  for (uint8_t i = 0; i < 6; i++) Serial.printf("%s:%s  ", IR_NAME[i], c[i] ? "CAR" : "-  ");
  Serial.println();

  // OLED
  if (oledOk) {
    uint8_t freeBays = 0;
    for (uint8_t i = 0; i < 4; i++) if (!c[i]) freeBays++;
    oled.clearDisplay();
    oled.setTextSize(1); oled.setCursor(0, 0);
    oled.printf("FREE %u/4   HW TEST", freeBays);
    for (uint8_t i = 0; i < 6; i++) {
      oled.setCursor((i % 3) * 43, 20 + (i / 3) * 18);
      oled.printf("%s:%s", IR_NAME[i], c[i] ? "X" : "-");
    }
    oled.setCursor(0, 56);
    oled.print((c[4] || c[5]) ? "GATE: OPEN" : "GATE: SHUT");
    oled.display();
  }
  delay(200);
}
