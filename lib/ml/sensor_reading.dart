// Data lingkungan dari perangkat IoT (ESP32 -> Firebase RTDB) untuk Plant Health Model v5.
// Dart murni (tanpa Flutter) agar dapat diuji.
//
// Kontrak data: dokumen "PHM_v5_kontrak_data.md" bagian 3.
//   - Field: suhu udara & kelembapan udara (DHT22), pH tanah, kelembapan tanah. Ketinggian air TIDAK diukur.
//   - Status per field (quality): ok | tidak_tersedia | di_luar_rentang | macet.
//   - Ringkasan riwayat 24 jam (EnvSummary) dari devices/<id>/history (tiap 60 detik).

/// Rentang WAJAR per sensor (validasi data, bukan rentang ideal agronomi). Kontrak bagian 3.1.
const Map<String, (double, double)> kValidRange = {
  'temp': (15.0, 42.0), // °C, DHT22 di dataran rendah tropis
  'hum': (20.0, 100.0), // % RH, DHT22
  'ph': (3.0, 9.0), // pH tanah; 0,0 dan 14,0 = batas constrain firmware
  'soil': (1.0, 100.0), // %; 0 = titik kalibrasi udara kering (probe tidak menyentuh tanah)
};

/// Lama nilai riwayat persis sama tanpa berubah agar sensor dianggap macet (nilai rancangan, belum diuji
/// di lahan). Sengaja panjang: firmware mengirim nilai yang dibulatkan (tanah 1 %, lainnya 0,1), sehingga
/// sensor sehat pun wajar mengulang angka yang sama beberapa menit (udara) atau beberapa jam (tanah, pH).
const Map<String, Duration> kStuckFor = {
  'temp': Duration(hours: 3),
  'hum': Duration(hours: 3),
  'ph': Duration(hours: 20),
  'soil': Duration(hours: 20),
};

/// Jumlah pembacaan identik minimal di dalam [kStuckFor], agar riwayat yang jarang tidak disebut macet.
const int kStuckRun = 10;

/// Nilai jenuh yang sah walaupun berulang (RH 100 % saat embun, tanah 100 % saat tergenang).
const Map<String, double> kSaturationOk = {'hum': 99.5, 'soil': 99.5};

/// Cakupan riwayat minimal (jam berisi data dari 24 jam) agar ringkasan dipakai (rancangan).
const int kMinHistoryHours = 18;

bool inValidRange(String key, double v) {
  final r = kValidRange[key];
  if (r == null) return true;
  return v >= r.$1 && v <= r.$2;
}

class SensorReading {
  final double? temperatureC; // suhu udara (DHT22)
  final double? airHumidityPct; // kelembapan udara (DHT22) — v5
  final double? soilPh;
  final double? soilMoisturePct;
  final DateTime timestamp; // waktu pembacaan sensor (NFR-19)

  /// Ringkasan riwayat 24 jam (null bila riwayat belum dimuat). v5.
  final EnvSummary? history;

  const SensorReading({
    this.temperatureC,
    this.airHumidityPct,
    this.soilPh,
    this.soilMoisturePct,
    required this.timestamp,
    this.history,
  });

  double? valueOf(String key) => switch (key) {
        'temp' => temperatureC,
        'hum' => airHumidityPct,
        'ph' => soilPh,
        'soil' => soilMoisturePct,
        _ => null,
      };
}

/// Satu baris riwayat sensor (null = field tidak dikirim).
class EnvSample {
  final DateTime time;
  final double? temp, hum, ph, soil;
  const EnvSample(this.time, {this.temp, this.hum, this.ph, this.soil});

  double? valueOf(String key) => switch (key) {
        'temp' => temp,
        'hum' => hum,
        'ph' => ph,
        'soil' => soil,
        _ => null,
      };
}

/// Ringkasan riwayat 24 jam (matriks relasi bagian 2). Semua nilai dihitung dari rata-rata per jam
/// dan hanya memakai nilai dalam rentang wajar.
class EnvSummary {
  final DateTime until; // waktu akhir jendela (saat ringkasan dihitung)
  final int coverageHours; // jumlah jam (0..24) yang punya data
  final int? rhHours90; // jumlah jam dengan rata-rata RH >= 90 %
  final int? rhHours85; // jumlah jam dengan rata-rata RH >= 85 %
  final double? tempMean; // suhu rata-rata 24 jam
  final double? soilMin; // kelembapan tanah per jam terendah
  final Set<String> stuck; // field yang macet (nilai identik selama kStuckFor)

  const EnvSummary({
    required this.until,
    required this.coverageHours,
    this.rhHours90,
    this.rhHours85,
    this.tempMean,
    this.soilMin,
    this.stuck = const {},
  });

  bool get enough => coverageHours >= kMinHistoryHours;
}

/// Menghitung ringkasan 24 jam terakhir dari [samples] (urutan bebas).
EnvSummary summarize24(List<EnvSample> samples, DateTime now) {
  final from = now.subtract(const Duration(hours: 24));
  final win = samples.where((s) => !s.time.isBefore(from) && !s.time.isAfter(now)).toList()
    ..sort((a, b) => a.time.compareTo(b.time));

  // rata-rata per jam, per field
  final sums = <String, List<double>>{
    for (final k in kValidRange.keys) k: List<double>.filled(24, 0),
  };
  final counts = <String, List<int>>{
    for (final k in kValidRange.keys) k: List<int>.filled(24, 0),
  };
  final anyHour = List<bool>.filled(24, false);
  for (final s in win) {
    var h = now.difference(s.time).inMinutes ~/ 60;
    if (h > 23) h = 23;
    for (final k in kValidRange.keys) {
      final v = s.valueOf(k);
      if (v == null || !inValidRange(k, v)) continue;
      sums[k]![h] += v;
      counts[k]![h] += 1;
      anyHour[h] = true;
    }
  }
  List<double> hourly(String k) => [
        for (var h = 0; h < 24; h++)
          if (counts[k]![h] > 0) sums[k]![h] / counts[k]![h],
      ];

  final rh = hourly('hum');
  final tp = hourly('temp');
  final sl = hourly('soil');
  double? mean(List<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

  // sensor macet: nilai terakhir persis sama selama kStuckFor (kecuali nilai jenuh yang sah)
  final stuck = <String>{};
  for (final k in kValidRange.keys) {
    double? last;
    DateTime? end, since;
    var n = 0;
    for (final s in win.reversed) {
      final v = s.valueOf(k);
      if (v == null) continue;
      if (last != null && v != last) break;
      last = v;
      end ??= s.time;
      since = s.time;
      n++;
    }
    if (last == null || n < kStuckRun) continue;
    final sat = kSaturationOk[k];
    if (sat != null && last >= sat) continue;
    if (end!.difference(since!) >= kStuckFor[k]!) stuck.add(k);
  }

  return EnvSummary(
    until: now,
    coverageHours: anyHour.where((b) => b).length,
    rhHours90: rh.isEmpty ? null : rh.where((v) => v >= 90).length,
    rhHours85: rh.isEmpty ? null : rh.where((v) => v >= 85).length,
    tempMean: mean(tp),
    soilMin: sl.isEmpty ? null : sl.reduce((a, b) => a < b ? a : b),
    stuck: stuck,
  );
}

/// Sumber data sensor.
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
