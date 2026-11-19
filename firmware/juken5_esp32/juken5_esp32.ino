// ESP32: baca ECU Juken 5+, kirim JSON yang SAMA lewat WebSocket (port 81) dan MQTT.
// Library: WebSockets (Markus Sattler), PubSubClient, ArduinoJson
#include <WiFi.h>
#include <WebSocketsServer.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>

// ---- Konfigurasi ----
const char* WIFI_SSID = "NAMA_WIFI_ATAU_HOTSPOT";
const char* WIFI_PASS = "PASSWORD";
const char* MQTT_HOST = "192.168.1.10";   // IP broker (Mosquitto) / hostname broker online
const int   MQTT_PORT = 1883;
const char* MQTT_USER = "juken5";
const char* MQTT_PASS = "GANTI_PASSWORD";
const char* MOTOR_ID  = "1";

const unsigned long WS_INTERVAL_MS   = 100;  // WebSocket lokal: cepat
const unsigned long MQTT_INTERVAL_MS = 500;  // MQTT jarak jauh: lebih jarang

WebSocketsServer ws(81);
WiFiClient net;
PubSubClient mqtt(net);

int  motorType = 1;       // type motor aktif
bool sendType  = true;    // kirim field "type" atau tidak
String topicTelemetry;

// ---- Ganti isi fungsi ini dengan pembacaan ECU yang sudah jalan ----
struct Ecu {
  int rpm; float speed; float tps; float afr; float battery;
  float iat; float ect; float ignition; int baseMap;
};
Ecu readEcu() {
  Ecu e = {0, 0, 0, 0, 0, 0, 0, 0, 1};
  // TODO: isi dari hasil baca ECU Juken 5+ kamu
  return e;
}

// Satu payload untuk dua jalur. Nama field sama dengan yang dibaca
// parseTelemetryJson() di Flutter.
String buildPayload() {
  Ecu e = readEcu();
  JsonDocument d;
  if (sendType) d["type"] = motorType;
  d["rpm"] = e.rpm;
  d["speed"] = e.speed;
  d["tps"] = e.tps;
  d["afr"] = e.afr;
  d["battery"] = e.battery;
  d["iat"] = e.iat;
  d["ect"] = e.ect;
  d["ignition"] = e.ignition;
  d["baseMap"] = e.baseMap;
  String s;
  serializeJson(d, s);
  return s;
}

void connectWifi() {
  WiFi.mode(WIFI_STA);   // mode station: bisa WS lokal DAN internet untuk MQTT
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  while (WiFi.status() != WL_CONNECTED) delay(300);
  Serial.print("IP ESP32: "); Serial.println(WiFi.localIP());
}

void connectMqtt() {
  if (mqtt.connected() || WiFi.status() != WL_CONNECTED) return;
  String cid = "esp32_" + String(MOTOR_ID);
  if (mqtt.connect(cid.c_str(), MQTT_USER, MQTT_PASS)) {
    Serial.println("MQTT tersambung");
  }
}

void setup() {
  Serial.begin(115200);
  topicTelemetry = String("juken5/") + MOTOR_ID + "/telemetry";
  connectWifi();
  ws.begin();
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
}

unsigned long lastWs = 0, lastMqtt = 0, lastTry = 0;

void loop() {
  ws.loop();
  mqtt.loop();
  unsigned long now = millis();

  // reconnect MQTT tanpa memblokir WebSocket
  if (!mqtt.connected() && now - lastTry > 5000) { lastTry = now; connectMqtt(); }
  if (WiFi.status() != WL_CONNECTED) WiFi.reconnect();

  if (now - lastWs >= WS_INTERVAL_MS) {
    lastWs = now;
    if (ws.connectedClients() > 0) {
      String p = buildPayload();
      ws.broadcastTXT(p);
    }
  }
  if (now - lastMqtt >= MQTT_INTERVAL_MS) {
    lastMqtt = now;
    if (mqtt.connected()) {
      String p = buildPayload();
      mqtt.publish(topicTelemetry.c_str(), p.c_str());
    }
  }
}