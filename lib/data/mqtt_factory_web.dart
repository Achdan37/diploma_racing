// lib/data/mqtt_factory_web.dart  (Chrome / Flutter Web)
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

MqttClient createMqttClient(String host, String clientId, int port) {
  final c = MqttBrowserClient.withPort('wss://$host/mqtt', clientId, port);
  c.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  c.setProtocolV311();
  return c;
}