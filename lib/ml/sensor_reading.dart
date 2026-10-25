// Data lingkungan dari perangkat IoT (ESP32 -> cloud). Belum terhubung: pakai NoSensorSource.
class SensorReading {
  final double? temperatureC;
  final double? soilPh;
  final double? soilMoisturePct;
  final DateTime timestamp; // waktu pembacaan sensor (NFR-19)

  const SensorReading({
    this.temperatureC,
    this.soilPh,
    this.soilMoisturePct,
    required this.timestamp,
  });
}

/// Sumber data sensor. Nanti diimplementasikan dengan Firebase/backend.
abstract class SensorSource {
  /// Pembacaan terbaru, atau null bila tidak ada data.
  SensorReading? latest();
}

class NoSensorSource implements SensorSource {
  const NoSensorSource();

  @override
  SensorReading? latest() => null;
}

/// Untuk uji coba UI tanpa perangkat IoT (nilai tetap).
class FixedSensorSource implements SensorSource {
  final SensorReading reading;
  const FixedSensorSource(this.reading);

  @override
  SensorReading? latest() => reading;
}
