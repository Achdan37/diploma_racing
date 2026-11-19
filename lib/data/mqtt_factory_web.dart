// lib/data/mqtt_factory_web.dart  (Chrome / Flutter Web)
// Browser tidak bisa TCP biasa; harus MQTT over WebSocket (broker listener ws).
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

MqttClient createMqttClient(String host, String clientId, int port) {
  final c = MqttBrowserClient.withPort('ws://$host', clientId, port);
  c.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  return c;
}