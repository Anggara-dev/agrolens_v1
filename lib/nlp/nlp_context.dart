// Fakta yang dipakai NLG Ask AgroLens. Diisi dari data aplikasi yang nyata (hasil scan / Riwayat,
// sensor IoT Firebase, tanggal tanam) oleh NlpChatService; NLG tidak pernah mengarang angka.

class ScanFacts {
  final bool available;
  final String? status; // terindikasi | sehat | waspada | tidak_pasti | null (mode simulasi/heuristik)
  final String? label; // Blast | Blight | Brown Spot | Tungro | Healthy
  final String title;
  final String? level; // tinggi | sedang | rendah (null bila dibaca dari Riwayat)
  final int health, maturity;
  final String phase, harvest;
  final String note;
  final String? advice;
  final int detections;
  final double? topConf;
  final DateTime? time;
  final String model;
  final String? risk; // Plant Health Model: rendah | sedang | tinggi | tidak_dapat_dinilai (null = tidak ada)

  const ScanFacts({
    required this.available, this.status, this.label, this.title = '', this.level, this.health = 0,
    this.maturity = 0, this.phase = '', this.harvest = '', this.note = '', this.advice, this.detections = 0,
    this.topConf, this.time, this.model = '', this.risk,
  });

  static const none = ScanFacts(available: false);
}

class SensorParamFact {
  final String key, label, ideal;
  final double lo, hi, value;
  const SensorParamFact(this.key, this.label, this.ideal, this.lo, this.hi, this.value);
}

class SensorFacts {
  final List<SensorParamFact> params; // hanya sensor yang aktif & pernah mengirim data
  final bool fresh;
  final DateTime? time;
  final bool metric;
  const SensorFacts({this.params = const [], this.fresh = false, this.time, this.metric = true});
}

class HistoryFact {
  final DateTime time;
  final String title;
  final int score;
  final String? label;
  const HistoryFact(this.time, this.title, this.score, this.label);
}

class NlpContext {
  final ScanFacts scan;
  final SensorFacts sensor;
  final List<HistoryFact> history; // terbaru lebih dulu
  final DateTime now;
  final int? daysSincePlanting;
  // ---- data lahan aktif (diisi pengguna di menu Lahan; null/kosong = belum diisi) ----
  final String? variety; // varietas padi, mis. "Inpari 32"
  final String? landName;
  final String? cropPhase; // vegetatif | reproduktif | pemasakan | lewat_umur | tidak_diketahui
  const NlpContext({
    required this.scan, required this.sensor, required this.history, required this.now, required this.daysSincePlanting,
    this.variety, this.landName, this.cropPhase,
  });
}
