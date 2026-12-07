// Format pesan JSON antara aplikasi Flutter dan tampilan Scan AR Unity (unity/Agrolens_AR_PTC).
// Kembaran Assets/AgroLens/Scripts/AgroMessages.cs; rincian di docs/UNITY_SCAN_AR.md.
// Dart murni (tanpa plugin), sehingga bisa diuji dengan `flutter test`.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color, Rect;

import '../../data.dart' show SensorData;
import '../../l10n.dart';
import '../../ml/detection.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/rice_gate.dart';

/// Nama GameObject dan method penerima di Unity (AgroBridge.OnFlutterMessage).
const String kUnityBridgeObject = 'AgroBridge';
const String kUnityBridgeMethod = 'OnFlutterMessage';

/// Pesan dari Unity ke Flutter.
class UnityEvent {
  final String type; // ready | frame | placed | detail | ask | clear | close | tracking
  final Map<String, dynamic> data;
  const UnityEvent(this.type, this.data);

  /// null bila bukan JSON yang dikenali.
  static UnityEvent? parse(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map<String, dynamic>) return null;
      final t = m['type'];
      if (t is! String || t.isEmpty) return null;
      return UnityEvent(t, m);
    } catch (_) {
      return null;
    }
  }

  String? get id => _str('id');
  String? get text => _str('text');
  String? get method => _str('method');
  double get distance => (data['distance'] as num?)?.toDouble() ?? 0;

  String? _str(String k) {
    final v = data[k];
    return v is String && v.isNotEmpty ? v : null;
  }
}

/// Gambar kamera dari Unity (pesan `frame`): JPEG yang sudah tegak.
class UnityFrame {
  final int seq, width, height, timeMs;
  final Uint8List jpg;

  /// Bagian gambar (0..1) yang tampak di layar HP; null = seluruh gambar (Unity versi lama).
  final Rect? view;

  /// Kecepatan putar kamera (derajat/detik) saat frame diambil, dari pelacakan AR; null = tidak dikirim.
  final double? motion;
  const UnityFrame(this.seq, this.width, this.height, this.timeMs, this.jpg, {this.view, this.motion});

  static UnityFrame? fromEvent(UnityEvent e) {
    if (e.type != 'frame') return null;
    final b64 = e.data['jpg'];
    if (b64 is! String || b64.isEmpty) return null;
    try {
      return UnityFrame(
        (e.data['seq'] as num?)?.toInt() ?? 0,
        (e.data['w'] as num?)?.toInt() ?? 0,
        (e.data['h'] as num?)?.toInt() ?? 0,
        (e.data['t'] as num?)?.toInt() ?? 0,
        base64Decode(b64),
        view: _viewOf(e.data),
        motion: _motionOf(e.data['motion']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Kecepatan putar dari Unity; tidak ada, negatif, atau bukan angka hingga -> null.
double? _motionOf(Object? v) {
  if (v is! num) return null;
  final d = v.toDouble();
  return d.isFinite && d >= 0 ? d : null;
}

/// vx1..vy2 dari Unity -> Rect 0..1; tidak ada atau tidak masuk akal -> null.
Rect? _viewOf(Map<String, dynamic> m) {
  double? n(String k) => (m[k] as num?)?.toDouble();
  final x1 = n('vx1'), y1 = n('vy1'), x2 = n('vx2'), y2 = n('vy2');
  if (x1 == null || y1 == null || x2 == null || y2 == null) return null;
  final r = Rect.fromLTRB(x1.clamp(0.0, 1.0), y1.clamp(0.0, 1.0), x2.clamp(0.0, 1.0), y2.clamp(0.0, 1.0));
  return r.width >= 0.1 && r.height >= 0.1 ? r : null;
}

/// Tahap analisis untuk panel HUD Unity.
enum UnityStage { idle, detect, classify, validate }

/// Menentukan tahap dari keadaan sesi: belum ada objek padi -> detect;
/// ada deteksi tapi validasi belum berjalan -> classify; validasi berjalan -> validate.
UnityStage stageFor({required bool riceInView, required double progress}) {
  if (!riceInView) return UnityStage.detect;
  if (progress <= 0.02) return UnityStage.classify;
  return UnityStage.validate;
}

double _r3(double v) => double.parse(v.toStringAsFixed(3));

/// Flutter -> Unity: hasil analisis satu frame (balasan untuk `frame` dengan [seq] yang sama).
Map<String, dynamic> frameResultMsg({
  required int seq,
  List<Detection> boxes = const [],
  double progress = 0,
  UnityStage stage = UnityStage.idle,
  String? hint,
}) =>
    {
      'type': 'frame_result',
      'seq': seq,
      'boxes': [
        for (final d in boxes)
          {
            'x1': _r3(d.x1.clamp(0.0, 1.0)),
            'y1': _r3(d.y1.clamp(0.0, 1.0)),
            'x2': _r3(d.x2.clamp(0.0, 1.0)),
            'y2': _r3(d.y2.clamp(0.0, 1.0)),
            'label': d.label,
            'conf': _r3(d.conf),
          },
      ],
      'progress': _r3(progress.clamp(0.0, 1.0)),
      'stage': stage.name,
      if (hint != null && hint.isNotEmpty) 'hint': hint,
    };

/// Flutter -> Unity: bacaan sensor IoT. Sensor yang tidak tersedia dihilangkan
/// (Unity mengisinya -999 = tidak ada).
Map<String, dynamic> sensorMsg(SensorData d, {required Set<String> available, required bool live, DateTime? time}) => {
      'type': 'sensor',
      if (available.contains('temp')) 'temp': _r1(d.temp),
      if (available.contains('hum')) 'hum': _r1(d.hum),
      if (available.contains('soil')) 'soil': _r1(d.soil),
      if (available.contains('ph')) 'ph': _r1(d.ph),
      'live': live,
      if (time != null) 'time': '${_two(time.hour)}.${_two(time.minute)}',
    };

double _r1(double v) => double.parse(v.toStringAsFixed(1));
String _two(int v) => v.toString().padLeft(2, '0');

/// Warna Flutter -> "#RRGGBB" untuk Unity.
String colorHex(Color c) {
  final argb = c.toARGB32();
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// Keyakinan minimal kotak deteksi yang digambar di HUD AR (kotak lemah sering muncul di objek bukan padi).
const double kMinArBoxConf = 0.45;

/// Porsi minimal warna tanaman di dalam kotak yang digambar di HUD AR. Lebih ketat daripada gerbang
/// analisis (10 %), karena kotak HUD tampil di atas kamera yang terus bergerak: kotak yang hanya
/// menyerempet tanaman (tepi layar, toolbar, meja) tidak digambar.
const double kMinArBoxPlant = 0.25;

/// Kotak yang digambar di HUD AR: objek padi (bukan kotak kanopi) dengan keyakinan cukup dan
/// isi kotak yang cukup berwarna tanaman ([grid] = grid warna tanaman frame itu; null = tanpa cek warna).
List<Detection> arDisplayBoxes(List<Detection> dets, {Uint8List? grid}) => [
      for (final d in dets)
        if (!isSceneBox(d) &&
            d.conf >= kMinArBoxConf &&
            (grid == null || grid.length != kPlantGrid * kPlantGrid || plantRatioAround(grid, d, expand: 1.0, minFrac: 0.0) >= kMinArBoxPlant))
          d
    ];

/// Flutter -> Unity: hasil tervalidasi yang ditempel sebagai label AR.
/// [seq] = nomor frame Unity yang menghasilkan validasi ini; Unity memakai posisi kamera saat frame itu
/// diambil, sehingga label tetap jatuh di tanaman yang sama walau HP sudah bergeser. [box] = kotak objek
/// (0..1) untuk mencari kedalaman tanaman dari titik fitur ARCore di dalamnya.
Map<String, dynamic> validatedMsg({
  required String id,
  required double u,
  required double v,
  int seq = 0,
  Detection? box,
  required String? label,
  required String title,
  required String status,
  String? term,
  String? risk,
  String? riskWhy,
  required String level,
  required Color color,
  required double score,
  required List<String> advice,
  Map<String, dynamic>? check,
  bool saved = false,
}) =>
    {
      'type': 'validated',
      'id': id,
      'u': _r3(u.clamp(0.0, 1.0)),
      'v': _r3(v.clamp(0.0, 1.0)),
      'seq': seq,
      if (box != null) ...{
        'bx1': _r3(box.x1.clamp(0.0, 1.0)),
        'by1': _r3(box.y1.clamp(0.0, 1.0)),
        'bx2': _r3(box.x2.clamp(0.0, 1.0)),
        'by2': _r3(box.y2.clamp(0.0, 1.0)),
      },
      'label': label ?? '',
      'title': title,
      'status': status,
      // PHM v5: istilah hasil (indikasi | dugaan | tampak sehat | belum dapat dipastikan) dan tingkat risiko
      // lingkungan (rendah | sedang | tinggi | tidak_dapat_dinilai) untuk chip dan lencana di kartu Unity.
      if (term != null) 'term': term,
      if (risk != null) 'risk': risk,
      // alasan tingkat risiko (riskWhyText), ditampilkan di bawah baris risiko pada lembar detail
      if (riskWhy != null && riskWhy.isNotEmpty) 'riskWhy': riskWhy,
      'level': level,
      'color': colorHex(color),
      // persen bulat (mis. 0,695 -> 0,70) agar angka di Unity sama dengan tingkat keyakinan PHM
      'score': (score.clamp(0.0, 1.0) * 100).round() / 100,
      'advice': advice,
      if (check != null) 'check': check,
      'saved': saved,
    };

/// Hasil PHM v5 -> blok `check` pada pesan `validated` (ValidationMsg di AgroMessages.cs).
/// Label 3D dan lembar detail Unity menampilkan: relasi tiap faktor lingkungan terhadap penyakit
/// (mendukung / tidak mendukung / perlu diperhatikan / tidak dapat dinilai), tingkat risiko, narasi
/// hubungan kamera–sensor, dan penyakit lain yang juga terdeteksi kamera.
Map<String, dynamic> phmCheckJson(PlantHealthResult h) {
  final links = [
    for (final l in h.links)
      if (l.relation != 'tidak_berkaitan' || l.factor != 'sensor' || h.label == 'Tungro') l,
  ];
  // Putusan hanya dari relasi lingkungan, dan hanya bila PHM menilai temuan kamera dan sensor layak digabung.
  final env = [
    if (h.relevance.combined)
      for (final l in links)
        if (l.factor != 'phase') l,
  ];
  final sup = env.where((l) => l.relation == 'mendukung').length;
  final notSup = env.where((l) => l.relation == 'tidak_mendukung').length;
  final verdict = h.term == 'tampak sehat'
      ? 'sesuai'
      : h.term == 'belum dapat dipastikan'
          ? 'tidak_dicek'
          : sup > 0 && notSup == 0
              ? 'didukung'
              : sup > 0
                  ? 'sebagian'
                  : notSup > 0
                      ? 'tidak_didukung'
                      : 'tidak_dicek';
  return {
    'v': verdict,
    'h': tr('Risiko ${riskName(h.risk)}', 'Risk: ${riskName(h.risk)}'),
    's': _checkText(h),
    'c': [
      for (final l in links)
        {
          's': _factorName(l.factor),
          'v': _factorValue(h, l.factor),
          'k': switch (l.relation) {
            'mendukung' => 'mendukung',
            'tidak_mendukung' => 'tidakMendukung',
            'perlu_diperhatikan' => 'catatan',
            'tidak_berkaitan' => 'normal',
            _ => 'tidakAda',
          },
          't': l.message,
        },
    ],
    if (h.alsoDetected.isNotEmpty)
      'o': [
        for (final n in h.alsoDetected)
          {
            'l': n,
            'sc': _r3((h.alsoDetectedScores[n] ?? h.fused[n] ?? 0.0).clamp(0.0, 1.0).toDouble()),
            'v': 'tidak_dicek',
            'h': tr('Juga terdeteksi kamera', 'Also detected by the camera'),
            's': '',
          },
      ],
  };
}

/// Narasi PHM, ditambah gejala yang tampak dan ciri yang perlu dipastikan di lahan (bila ada temuan penyakit).
String _checkText(PlantHealthResult h) {
  final signs = h.visual.knowledge?.signs ?? const <String>[];
  if (signs.isEmpty) return healthNarrative(h);
  return '${healthNarrative(h)}\n\n${h.visual.description} ${tr('Pastikan di lahan', 'Confirm in the field')}: ${signs.first}';
}

String _factorName(String f) => switch (f) {
      'airHumidity' => tr('Kelembapan udara', 'Air humidity'),
      'airTemp' => tr('Suhu udara', 'Air temperature'),
      'soilMoisture' => tr('Kelembapan tanah', 'Soil moisture'),
      'soilPh' => tr('pH tanah', 'Soil pH'),
      'phase' => tr('Fase tanaman', 'Growth stage'),
      _ => tr('Sensor IoT', 'IoT sensors'),
    };

const _factorSensor = {'airHumidity': 'hum', 'airTemp': 'temp', 'soilMoisture': 'soil', 'soilPh': 'ph'};

String _factorValue(PlantHealthResult h, String f) {
  if (f == 'phase') {
    final c = h.crop;
    return '${phaseName(c.phase)}${c.hst == null ? '' : tr(' · ${c.hst} HST', ' · ${c.hst} DAP')}';
  }
  final k = _factorSensor[f];
  final v = k == null ? null : h.fields[k]?.value;
  if (v == null) return '–';
  return switch (k) { 'temp' => '${decStr(v)} °C', 'ph' => decStr(v), _ => '${v.round()} %' };
}

/// Perintah sederhana Flutter -> Unity: clear | pause | resume | demo | eco (mode hemat) | normal.
Map<String, dynamic> commandMsg(String type) => {'type': type};

/// Flutter -> Unity: bahasa tampilan ('id' | 'en'). Dikirim saat Unity siap dan setiap bahasa diganti;
/// Unity (AgroBridge -> Loc.SetLang) mengganti teks HUD, label 3D, dan lembar detail.
Map<String, dynamic> langMsg(String code) => {'type': 'lang', 'lang': code == 'en' ? 'en' : 'id'};

/// Kotak objek untuk label: keyakinan tertinggi (selain kotak kanopi). null bila tidak ada.
Detection? anchorBox(List<Detection> dets) {
  Detection? best;
  for (final d in dets) {
    if (isSceneBox(d)) continue;
    if (best == null || d.conf > best.conf) best = d;
  }
  return best;
}

/// Titik tanaman (u, v) untuk label: tengah kotak objek dengan keyakinan tertinggi (selain kotak kanopi).
(double, double) anchorPoint(List<Detection> dets) {
  final d = anchorBox(dets);
  if (d == null) return (0.5, 0.5);
  return ((d.x1 + d.x2) / 2, (d.y1 + d.y2) / 2);
}

/// RGBA 8-bit (hasil dekode JPEG) -> RGB 8-bit untuk FrameInput.fromRgb.
Uint8List rgbaToRgb(Uint8List rgba, int width, int height) {
  final n = width * height;
  final out = Uint8List(n * 3);
  for (var p = 0, i = 0, o = 0; p < n; p++, i += 4, o += 3) {
    out[o] = rgba[i];
    out[o + 1] = rgba[i + 1];
    out[o + 2] = rgba[i + 2];
  }
  return out;
}
