// lib/data/mqtt_client_factory.dart
// Otomatis memilih implementasi: web (Chrome) atau HP/desktop.
export 'mqtt_factory_io.dart'
    if (dart.library.js_interop) 'mqtt_factory_web.dart';