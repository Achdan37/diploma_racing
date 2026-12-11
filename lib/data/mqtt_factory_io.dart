// lib/data/mqtt_factory_io.dart  (Android, iOS, Windows)
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

MqttClient createMqttClient(String host, String clientId, int port) {
  final c = MqttServerClient.withPort(host, clientId, port);
  c.secure = true;
  c.setProtocolV311();
  return c;
}