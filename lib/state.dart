import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n.dart';
import 'cloud.dart';
import 'data.dart';
import 'land.dart';
import 'ml/crop_context.dart';
import 'ml/detection.dart';
import 'ml/sensor_reading.dart' show EnvSample, summarize24;
import 'sync_diff.dart';
import 'system_notifications.dart';

const _monId = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const _monEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthShort(int m) => (isEn ? _monEn : _monId)[m - 1];
String two(int n) => n.toString().padLeft(2, '0');
String fmtDate(DateTime d) => '${d.day} ${monthShort(d.month)} ${d.year}';
String fmtHm(DateTime d) => '${two(d.hour)}.${two(d.minute)}';
String fmtTime(DateTime d) => '${fmtHm(d)} WIB';
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String relTime(DateTime t) {
  final n = DateTime.now();
  if (sameDay(t, n)) return fmtHm(t);
  if (sameDay(t, n.subtract(const Duration(days: 1)))) return tr('Kemarin', 'Yesterday');
  return '${t.day} ${monthShort(t.month)}';
}

class ScanRecord {
  final DateTime time;
  final String title, status, note;
  final int score, maturity, spot;
  final bool pest;
  /// Nilai sensor saat pemeriksaan; null = tidak tersedia (PHM v5: tanpa angka bawaan, NFR-09/NFR-19).
  final double? temp, hum, ph, soil;
  final DateTime? started; // Waktu_Mulai_Deteksi; [time] = Waktu_Validasi (ERD)
  final String model; // versi model CV/PHM (NFR-17)
  final String? label, advice; // hasil ML: kelas penyakit & rekomendasi Plant Health Model
  final int? conf; // Skor_Keyakinan (ERD, FR-46): keyakinan Plant Health Model 0..100
  final String? level; // tinggi | sedang | rendah
  final List<Detection> dets; // kotak deteksi YOLO (0..1), untuk digambar di atas gambar riwayat
  final DateTime? sensorAt; // waktu pembacaan data sensor yang dipakai (FR-32, NFR-19)
  final String? source; // 'ar' = dari Scan AR (FR-33); null = riwayat lama sebelum Scan AR
  // ---- PHM v5 (kontrak data bagian 6) ----
  final String? term; // indikasi | dugaan | tampak sehat | belum dapat dipastikan
  final String? risk; // rendah | sedang | tinggi | tidak_dapat_dinilai
  final String? phase; // fase pertumbuhan saat pemeriksaan
  final int? hst;
  final String? variety;
  final String? sensorFreshness; // terkini | terlambat | usang | tidak_valid | tidak_tersedia
  final Map<String, String>? sensorQuality; // temp/hum/ph/soil -> ok | tidak_tersedia | di_luar_rentang | macet
  bool get fromAr => source == 'ar';
  const ScanRecord({
    required this.time, required this.title, required this.status, required this.note,
    required this.score, required this.maturity, required this.pest,
    this.spot = 88, this.temp, this.hum, this.ph, this.soil, this.started, this.model = modelVersion,
    this.label, this.advice, this.conf, this.level, this.dets = const [], this.sensorAt, this.source,
    this.term, this.risk, this.phase, this.hst, this.variety, this.sensorFreshness, this.sensorQuality,
  });
  double? get validSec => started == null ? null : time.difference(started!).inMilliseconds / 1000;
  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(), 'ts': started?.toIso8601String(), 'model': model, 'title': title, 'status': status, 'note': note, 'score': score, 'mat': maturity, 'spot': spot, 'pest': pest,
        if (temp != null) 'temp': temp,
        if (hum != null) 'hum': hum,
        if (ph != null) 'ph': ph,
        if (soil != null) 'soil': soil,
        if (term != null) 'term': term,
        if (risk != null) 'risk': risk,
        if (phase != null) 'phase': phase,
        if (hst != null) 'hst': hst,
        if (variety != null && variety!.isNotEmpty) 'variety': variety,
        if (sensorFreshness != null) 'sfresh': sensorFreshness,
        if (sensorQuality != null) 'squal': sensorQuality,
        if (label != null) 'label': label,
        if (advice != null) 'advice': advice,
        if (conf != null) 'conf': conf,
        if (level != null) 'level': level,
        if (sensorAt != null) 'st': sensorAt!.toIso8601String(),
        if (source != null) 'src': source,
        if (dets.isNotEmpty) 'dets': [for (final d in dets) {'l': d.label, 'c': d.conf, 'b': [d.x1, d.y1, d.x2, d.y2]}],
      };
  factory ScanRecord.fromJson(Map<String, dynamic> j) => ScanRecord(
        time: DateTime.parse(j['t']), started: j['ts'] == null ? null : DateTime.parse(j['ts']), model: (j['model'] ?? modelVersion) as String,
        title: j['title'], status: j['status'], note: j['note'], score: j['score'], maturity: j['mat'], pest: j['pest'],
        spot: (j['spot'] ?? 88) as int, temp: (j['temp'] as num?)?.toDouble(), hum: (j['hum'] as num?)?.toDouble(), ph: (j['ph'] as num?)?.toDouble(), soil: (j['soil'] as num?)?.toDouble(),
        term: j['term'] as String?, risk: j['risk'] as String?, phase: j['phase'] as String?, hst: (j['hst'] as num?)?.toInt(),
        variety: j['variety'] as String?, sensorFreshness: j['sfresh'] as String?,
        sensorQuality: j['squal'] is Map ? (j['squal'] as Map).map((k, v) => MapEntry(k.toString(), v.toString())) : null,
        label: j['label'] as String?, advice: j['advice'] as String?,
        conf: (j['conf'] as num?)?.toInt(), level: j['level'] as String?, dets: _decDets(j['dets']),
        sensorAt: j['st'] is String ? DateTime.tryParse(j['st'] as String) : null,
        source: j['src'] as String?);

  static List<Detection> _decDets(Object? raw) {
    if (raw is! List) return const [];
    final out = <Detection>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final b = e['b'];
      if (b is! List || b.length != 4) continue;
      out.add(Detection(e['l'] as String, (e['c'] as num).toDouble(), (b[0] as num).toDouble(), (b[1] as num).toDouble(),
          (b[2] as num).toDouble(), (b[3] as num).toDouble()));
    }
    return out;
  }
}

class Device {
  final String name, type, key; // key = parameter sensor yang dibaca
  bool on;
  Device(this.name, this.type, this.key, this.on);
}

class NotifItem {
  final int id;
  final String title, sub, level, icon, action; // level: warn|alert|ok
  final DateTime time;
  bool read;
  NotifItem(this.id, this.title, this.sub, this.level, this.icon, this.time, {this.action = '', this.read = false});
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'sub': sub, 'level': level, 'icon': icon, 'action': action, 't': time.toIso8601String(), 'read': read};
  factory NotifItem.fromJson(Map<String, dynamic> j) => NotifItem(j['id'], j['title'], j['sub'] ?? '', j['level'], j['icon'], DateTime.parse(j['t']), action: j['action'] ?? '', read: j['read'] ?? false);
}

class ChatThread {
  final String id;
  String title;
  DateTime time;
  bool unread;
  final List<(bool, String)> msgs;
  ChatThread(this.id, this.title, this.time, this.msgs, {this.unread = false});
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 't': time.toIso8601String(), 'unread': unread, 'm': msgs.map((e) => {'u': e.$1, 'x': e.$2}).toList()};
  factory ChatThread.fromJson(Map<String, dynamic> j) => ChatThread(j['id'], j['title'], DateTime.parse(j['t']),
      ((j['m'] as List?) ?? const []).map((e) => ((e['u'] as bool), (e['x'] as String))).toList(), unread: j['unread'] ?? false);
}

String _hash(String s) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode('agrolens|$s')) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16);
}

class AppState extends ChangeNotifier {
  bool loggedIn = false, metric = true;
  bool deviceOnline = true; // dari status perangkat di cloud (FR-42)
  String? sensorError; // penyebab data alat gagal dibaca dari cloud (ditampilkan di Monitor)
  String name = '404 not Found', email = '404notfound@gmail.com', phone = '', lang = kLangId;
  // Kunci tetap Bahasa Indonesia (dipakai sebagai kunci preferensi tersimpan); teks tampilan: [notifLabel].
  final Map<String, bool> notif = {'Peringatan hama': true, 'Sensor di luar batas ideal': true, 'Jadwal panen': true, 'Pengingat scan harian': false};
  final List<Device> devices = [
    Device('Sensor Suhu Udara', 'DHT22', 'temp', true),
    Device('Sensor Kelembapan Udara', 'DHT22', 'hum', true),
    Device('Sensor pH Tanah', 'pH probe', 'ph', true),
    Device('Sensor Kelembapan Tanah', 'Soil Moisture + Probe', 'soil', true),
  ];

  /// Nama perangkat sesuai bahasa aktif.
  static String deviceName(Device d) => switch (d.key) {
        'temp' => tr('Sensor Suhu Udara', 'Air Temperature Sensor'),
        'hum' => tr('Sensor Kelembapan Udara', 'Air Humidity Sensor'),
        'ph' => tr('Sensor pH Tanah', 'Soil pH Sensor'),
        'soil' => tr('Sensor Kelembapan Tanah', 'Soil Moisture Sensor'),
        _ => d.name,
      };

  /// Teks tampilan preferensi notifikasi ([notif] memakai kunci Bahasa Indonesia).
  static String notifLabel(String key) => switch (key) {
        // kunci lama 'Peringatan hama' dipertahankan agar preferensi tersimpan tetap terbaca; model mendeteksi penyakit
        'Peringatan hama' => tr('Peringatan penyakit', 'Disease alerts'),
        'Sensor di luar batas ideal' => tr('Sensor di luar batas ideal', 'Sensor out of ideal range'),
        'Jadwal panen' => tr('Jadwal panen', 'Harvest schedule'),
        'Pengingat scan harian' => tr('Pengingat scan harian', 'Daily scan reminder'),
        _ => key,
      };

  /// Mengganti bahasa aplikasi (FR preferensi bahasa). Disimpan di SharedPreferences dan langsung berlaku.
  void setLang(String v) {
    final l = langFromName(v);
    update(() => lang = l == AppLang.en ? kLangEn : kLangId);
    appLang.value = l;
    checkReminders(); // teks pengingat terjadwal ikut berganti bahasa
  }
  List<ScanRecord> records = [];
  List<NotifItem> notifs = [];
  List<ChatThread> threads = [];
  List<Map<String, String>> users = [];
  List<Land> lands = []; // entitas Lahan (ERD) milik pengguna
  String? activeLandId;
  final Set<String> _active = {};
  Map<String, Object?> _pushed = {}; // salinan terakhir yang dikirim ke cloud (sinkron per item)
  // Keadaan terakhir yang sudah dikonfirmasi server, disimpan di perangkat. Selisihnya dengan data lokal =
  // perubahan yang belum terkirim (mis. Scan saat offline), yang tidak boleh hilang saat data cloud dimuat.
  Map<String, Object?>? _base;
  String? _baseUid;
  Timer? _reminders;
  SharedPreferences? _p;
  UserStore? _store; // users/{uid} di Realtime Database; null = mode lokal / belum masuk
  bool _synced = false; // true setelah data cloud dimuat; sebelum itu jangan menimpa cloud
  bool _deniedShown = false;
  Timer? _sync;

  /// Lahan aktif (yang ditampilkan di Home, Monitor, dan hasil Scan). null = belum ada data lahan.
  Land? get land {
    if (lands.isEmpty) return null;
    return lands.firstWhere((l) => l.id == activeLandId, orElse: () => lands.first);
  }

  /// Konteks tanaman lahan aktif untuk PHM v5 (bila tanggal tanam kosong,
  /// fase = tidak_diketahui; kontrak data bagian 4.3).
  CropContext cropContext(DateTime now) {
    final l = land;
    if (l == null) return CropContext.unknown;
    return CropContext.fromPlanting(l.plant, now,
        variety: l.variety.isEmpty ? null : l.variety,
        durationHss: l.durationHss,
        method: l.method,
        seedlingAge: l.seedlingAge,
        landName: l.name);
  }

  /// HST dari tanggal tanam lahan aktif; null bila tanggal tanam belum diisi.
  int? get daysSincePlanting => land?.daysSincePlanting(DateTime.now());
  int get activeDevices => devices.where((d) => d.on).length;
  bool get iotOnline => activeDevices > 0 && deviceOnline;

  /// Sensor tersedia bila diaktifkan pengguna dan sudah pernah mengirim data.
  bool sensorOn(String key) => sensorTime.value != null && devices.any((d) => d.key == key && d.on);
  Set<String> get availableSensors => {for (final s in sensorSpecs) if (sensorOn(s.key)) s.key};

  /// Data dianggap terkini bila dibaca kurang dari [offlineAfter] lalu (NFR-09).
  bool get sensorFresh {
    final t = sensorTime.value;
    return iotOnline && t != null && serverNow().difference(t) < offlineAfter;
  }
  ScanRecord? get latest => records.isEmpty ? null : records.first;
  int get unreadNotif => notifs.where((n) => !n.read).length;
  int get unreadChat => threads.where((t) => t.unread).length;
  ScanResult get lastResult {
    final r = latest;
    return r == null
        ? ScanResult(87, 90, false, tr('Bulir menguning merata (±90%).', 'Grains evenly yellowing (±90%).'))
        : ScanResult(r.score, r.maturity, r.pest, r.note, spot: r.spot);
  }

  String temp(num c) => metric ? '${c.round()}°C' : '${(c * 9 / 5 + 32).round()}°F';
  String sv(String key, double v) => switch (key) {
        'temp' => metric ? '${v.round()} °C' : '${(v * 9 / 5 + 32).round()} °F',
        'ph' => decStr(v),
        _ => '${v.round()} %',
      };

  int get monthCount {
    final n = DateTime.now();
    return records.where((r) => r.time.year == n.year && r.time.month == n.month).length;
  }

  int get streak {
    var d = DateTime.now();
    if (!records.any((r) => sameDay(r.time, d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (records.any((r) => sameDay(r.time, d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  // ---------- load / save ----------
  /// [cloud] = false hanya untuk tes: memuat data dari perangkat tanpa menyentuh Firebase.
  Future<void> load({bool cloud = useFirebase}) async {
    final p = _p = await SharedPreferences.getInstance();
    loggedIn = p.getBool('loggedIn') ?? false;
    metric = p.getBool('metric') ?? true;
    name = p.getString('name') ?? name;
    email = p.getString('email') ?? email;
    phone = p.getString('phone') ?? phone;
    lang = langFromName(p.getString('lang')) == AppLang.en ? kLangEn : kLangId;
    appLang.value = langFromName(lang);
    for (final k in notif.keys.toList()) {
      notif[k] = p.getBool('n_$k') ?? notif[k]!;
    }
    for (var i = 0; i < devices.length; i++) {
      devices[i].on = p.getBool('d_$i') ?? true;
    }
    List<T> dec<T>(String k, T Function(Map<String, dynamic>) f, List<T> Function() seed) {
      final raw = p.getString(k);
      return raw == null ? seed() : (jsonDecode(raw) as List).map((e) => f(e as Map<String, dynamic>)).toList();
    }
    // Data contoh hanya untuk mode lokal; akun Firebase dimulai dari data miliknya sendiri.
    records = dec('records', ScanRecord.fromJson, useFirebase ? () => <ScanRecord>[] : _seedRecords);
    notifs = dec('notifs', NotifItem.fromJson, useFirebase ? () => <NotifItem>[] : _seedNotifs);
    threads = dec('threads', ChatThread.fromJson, useFirebase ? () => <ChatThread>[] : _seedThreads);
    lands = _decodeLands(p.getString('lands'));
    activeLandId = p.getString('activeLand');
    _loadBase(p.getString('syncBase'));
    final u = p.getString('users');
    users = u == null
        ? [{'name': '404 not Found', 'email': '404notfound@gmail.com', 'phone': '', 'pass': _hash('agrolens123')}]
        : (jsonDecode(u) as List).map((e) => Map<String, String>.from(e as Map)).toList();
    if (cloud) {
      // Sesi Firebase tersimpan di perangkat; data cloud dimuat di latar agar aplikasi cepat terbuka.
      final user = fbAuth.currentUser;
      loggedIn = user != null;
      if (user != null) unawaited(_attach(user.uid, user.displayName, user.email));
    }
    _save();
    _reminders ??= Timer.periodic(const Duration(minutes: 30), (_) => checkReminders());
    checkReminders();
  }

  static List<Land> _decodeLands(String? raw) {
    if (raw == null) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['id'] is String) Land.fromJson(e['id'] as String, Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }

  // ---------- sinkron cloud (users/{uid}) ----------
  /// Memuat data pengguna dari cloud. Gagal (offline) = pakai cache lokal dan coba lagi 15 detik kemudian.
  Future<void> _attach(String uid, String? displayName, String? mail) async {
    final store = _store = UserStore(uid);
    _synced = false;
    // Identitas dari Firebase Auth dipakai langsung, jadi tidak pernah tampil akun sebelumnya.
    name = displayName ?? mail?.split('@').first ?? 'Petani AgroLens';
    email = (mail ?? '').toLowerCase();
    Map<String, dynamic>? remote;
    try {
      remote = await store.load();
    } catch (e) {
      if (e is FirebaseException && e.code == 'permission-denied' && !_deniedShown) {
        _deniedShown = true;
        notify(tr('Data akun gagal dimuat dari cloud', 'Failed to load account data from the cloud'),
            tr('Akses ditolak: publish database.rules.json di Firebase Console', 'Access denied: publish database.rules.json in the Firebase Console'), 'alert', 'wifioff');
      }
      Timer(const Duration(seconds: 15), () {
        if (_store == store && !_synced) _attach(uid, displayName, mail);
      });
      return;
    }
    if (_store != store) return;
    _synced = true;
    applyRemote(remote, uid: uid, displayName: displayName, mail: mail);
  }

  /// Memasang data cloud ke aplikasi. Perubahan lokal yang belum terkirim (dibuat saat offline) dipertahankan
  /// di atas data cloud, lalu ikut dikirim oleh sinkron berikutnya.
  @visibleForTesting
  void applyRemote(Map<String, dynamic>? remote, {required String uid, String? displayName, String? mail}) {
    final pending = _baseUid == uid ? pendingUpdates(_base, _flat()) : const <String, Object?>{};
    final prof = remote?['profile'];
    name = (prof is Map ? prof['name'] as String? : null) ?? displayName ?? mail?.split('@').first ?? 'Petani AgroLens';
    email = (mail ?? (prof is Map ? prof['email'] as String? : null) ?? '').toLowerCase();
    phone = (prof is Map ? prof['phone'] as String? : null) ?? '';
    records = nodeList(remote?['records']).map(ScanRecord.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    notifs = nodeList(remote?['notifs']).map(NotifItem.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    threads = nodeList(remote?['threads']).map(ChatThread.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    final rl = plain(remote?['lands']);
    lands = [
      if (rl is Map)
        for (final e in rl.entries)
          if (e.value is Map) Land.fromJson(e.key.toString(), Map<String, dynamic>.from(e.value as Map)),
    ]..sort((a, b) => a.id.compareTo(b.id));
    activeLandId = remote?['activeLand'] as String?;
    _pushed = flattenUserNode(remote); // titik awal sinkron per item
    _baseUid = uid;
    _base = _flat();
    if (pending.isNotEmpty) _useFlat(applyUpdates(_flat(), pending));
    if (remote == null) {
      notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, tr('Selamat datang di AgroLens!', 'Welcome to AgroLens!'),
          tr('Lengkapi profil akun Anda', 'Complete your account profile'), 'ok', 'plant', DateTime.now(), action: 'profile'));
    }
    update(() {});
    _saveBase(); // setelah data lokal tersimpan: base tidak boleh lebih baru dari data lokal
    checkReminders();
  }

  /// Data pengguna sebagai path per item, sama dengan bentuk di users/{uid}.
  Map<String, Object?> _flat() => {
        'profile': {'name': name, 'email': email, 'phone': phone},
        for (final r in records) 'records/${r.time.millisecondsSinceEpoch}': r.toJson(),
        for (final n in notifs.take(100)) 'notifs/${n.id}': n.toJson(),
        for (final t in threads) 'threads/${t.id}': t.toJson(),
        for (final l in lands) 'lands/${l.id}': l.toJson(),
        'activeLand': activeLandId,
      };

  /// Kebalikan [_flat] untuk koleksi dan lahan aktif.
  void _useFlat(Map<String, Object?> flat) {
    List<(String, Map<String, dynamic>)> items(String k) => [
          for (final e in flat.entries)
            if (e.key.startsWith('$k/') && e.value is Map) (e.key.substring(k.length + 1), Map<String, dynamic>.from(e.value as Map)),
        ];
    records = [for (final (_, j) in items('records')) ScanRecord.fromJson(j)]..sort((a, b) => b.time.compareTo(a.time));
    notifs = [for (final (_, j) in items('notifs')) NotifItem.fromJson(j)]..sort((a, b) => b.time.compareTo(a.time));
    threads = [for (final (_, j) in items('threads')) ChatThread.fromJson(j)]..sort((a, b) => b.time.compareTo(a.time));
    lands = [for (final (id, j) in items('lands')) Land.fromJson(id, j)]..sort((a, b) => a.id.compareTo(b.id));
    activeLandId = flat['activeLand'] as String?;
  }

  void _loadBase(String? raw) {
    _base = null;
    _baseUid = null;
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map;
      _base = Map<String, Object?>.from(j['data'] as Map);
      _baseUid = j['uid'] as String;
    } catch (_) {
      _base = null;
    }
  }

  void _saveBase() {
    final p = _p;
    if (p == null) return;
    if (_base == null || _baseUid == null) {
      p.remove('syncBase');
    } else {
      p.setString('syncBase', jsonEncode({'uid': _baseUid, 'data': _base}));
    }
  }

  /// Akun [uid] baru masuk di perangkat ini: mulai dari kosong, dan semua yang dibuat sebelum data cloud
  /// selesai dimuat dianggap belum terkirim.
  void _startUser(String uid) {
    _clearUserData();
    _baseUid = uid;
    _base = {};
    _saveBase();
  }

  void _pushLater() {
    if (_store == null || !_synced) return;
    _sync?.cancel();
    _sync = Timer(const Duration(milliseconds: 800), _pushNow);
  }

  // Offline: Firebase menyimpan antrean tulis dan mengirimnya saat online.
  Future<void> _pushNow() async {
    final st = _store;
    if (st == null || !_synced) return;
    final next = {..._flat(), 'activeLand': land?.id};
    final updates = diffUpdates(_pushed, next);
    if (updates.isEmpty) return;
    _pushed = next; // Firebase mengantre tulisan saat offline dan mengirimnya ketika online lagi
    try {
      await st.push(updates); // selesai setelah server menerima
    } catch (_) {
      return; // tetap dianggap belum terkirim; dikirim lagi saat aplikasi dibuka berikutnya
    }
    if (_store != st || _base == null) return;
    _base = applyUpdates(_base!, updates);
    _saveBase();
  }

  /// Memperbarui tampilan tanpa menyimpan (dipakai untuk data sensor yang sering berubah).
  void refresh() => notifyListeners();

  void _clearUserData() {
    _sync?.cancel();
    _store = null;
    _synced = false;
    name = '';
    email = '';
    phone = '';
    records = [];
    notifs = [];
    threads = [];
    lands = [];
    activeLandId = null;
    _pushed = {};
    _base = null;
    _baseUid = null;
    _saveBase();
  }

  void _save() {
    final p = _p;
    if (p == null) return;
    p.setBool('loggedIn', loggedIn);
    p.setBool('metric', metric);
    p.setString('name', name);
    p.setString('email', email);
    p.setString('phone', phone);
    p.setString('lang', lang);
    for (final e in notif.entries) {
      p.setBool('n_${e.key}', e.value);
    }
    for (var i = 0; i < devices.length; i++) {
      p.setBool('d_$i', devices[i].on);
    }
    p.setString('records', jsonEncode(records.map((e) => e.toJson()).toList()));
    p.setString('notifs', jsonEncode(notifs.map((e) => e.toJson()).toList()));
    p.setString('threads', jsonEncode(threads.map((e) => e.toJson()).toList()));
    p.setString('users', jsonEncode(users));
    p.setString('lands', jsonEncode([for (final l in lands) {'id': l.id, ...l.toJson()}]));
    if (activeLandId == null) {
      p.remove('activeLand');
    } else {
      p.setString('activeLand', activeLandId!);
    }
    _pushLater();
  }

  void update(void Function() f) {
    f();
    _save();
    notifyListeners();
  }

  // ---------- seeds ----------
  DateTime _d(int back, int h, int m) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day - back, h, m);
  }

  List<ScanRecord> _seedRecords() => [
        ScanRecord(time: _d(0, 6, 0), temp: 28, hum: 74, ph: 6.4, soil: 62, title: 'Scan daun rutin', score: 92, status: 'normal', maturity: 88, pest: false, spot: 88, note: 'Kondisi membaik dibanding kemarin.'),
        ScanRecord(time: _d(1, 6, 0), temp: 28, hum: 74, ph: 6.4, soil: 62, title: 'Scan daun – bercak ringan', score: 88, status: 'pantau', maturity: 85, pest: false, spot: 70, note: 'Bercak ringan terdeteksi.'),
        ScanRecord(time: _d(6, 6, 0), temp: 28, hum: 74, ph: 6.4, soil: 62, title: 'Scan daun – sehat', score: 95, status: 'baik', maturity: 70, pest: false, spot: 96, note: 'Tanaman sehat.'),
        ScanRecord(time: _d(12, 6, 0), temp: 28, hum: 74, ph: 6.4, soil: 62, title: 'Scan daun – blas', score: 71, status: 'gangguan', maturity: 55, pest: true, spot: 52, note: 'Terindikasi blas.', label: 'Blast'),
      ];

  List<NotifItem> _seedNotifs() => [
        NotifItem(1, 'pH tanah turun ke 5,2, di bawah', 'batas ideal 5.5–7.0', 'warn', 'ph', _d(0, 9, 45), action: 'monitor'),
        NotifItem(2, 'Kesehatan padi: Perlu Perhatian.', 'Lakukan Scan untuk cek visual', 'alert', 'plant', _d(0, 9, 30), action: 'scan'),
        NotifItem(3, 'Kelembapan tanah 62% kembali', 'Optimal', 'ok', 'drop', _d(0, 8, 15), action: 'monitor'),
        NotifItem(4, 'Suhu udara 28 °C berada di', 'rentang ideal 24–32 °C', 'ok', 'temp', _d(1, 15, 0), read: true, action: 'monitor'),
        NotifItem(5, 'Perangkat IoT terhubung kembali', 'Data sensor kembali diperbarui', 'ok', 'wifi', _d(2, 8, 0), read: true, action: 'devices'),
        NotifItem(6, 'Perangkat IoT terputus', 'Periksa daya dan koneksi Wi-Fi', 'alert', 'wifioff', _d(2, 7, 0), read: true, action: 'devices'),
        NotifItem(7, 'Kelembapan tanah rendah, 32%', 'di bawah batas ideal', 'warn', 'drop', _d(4, 10, 0), read: true, action: 'monitor'),
        NotifItem(8, 'Selamat datang di AgroLens!', 'Lengkapi profil akun Anda', 'ok', 'plant', _d(9, 9, 0), read: true, action: 'profile'),
      ];

  List<ChatThread> _seedThreads() => [
        ChatThread('s1', 'Kapan waktu panen?', _d(0, 9, 10), [(true, 'Kapan waktu panen?'), (false, 'Perkiraan panen ±7–10 hari lagi. Bisa bergeser sesuai varietas dan cuaca.')], unread: true),
        ChatThread('s2', 'Perlu pengairan?', _d(1, 16, 30), [(true, 'Perlu pengairan?'), (false, 'Hentikan pengairan menjelang panen agar gabah kering merata.')], unread: true),
      ];

  // ---------- auth: Firebase Auth di Android, akun lokal di web ----------
  bool userExists(String e) => users.any((u) => u['email'] == e.trim().toLowerCase());

  void _signIn(Map<String, String> u) {
    name = u['name']!;
    email = u['email']!;
    phone = u['phone'] ?? '';
    loggedIn = true;
  }

  Future<String?> login(String id, String pass) async {
    final k = id.trim().toLowerCase();
    if (useFirebase) {
      if (!k.contains('@')) return tr('Masuk memakai email yang terdaftar.', 'Sign in with your registered email.');
      try {
        final cred = await fbAuth.signInWithEmailAndPassword(email: k, password: pass);
        final u = cred.user!;
        _startUser(u.uid);
        await _attach(u.uid, u.displayName, u.email);
        update(() => loggedIn = true);
        return null;
      } catch (e) {
        return authMessage(e);
      }
    }
    final u = users.where((u) => u['email'] == k || (u['phone']!.isNotEmpty && u['phone'] == k)).toList();
    if (u.isEmpty) return tr('Akun tidak ditemukan.', 'Account not found.');
    if (u.first['pass'] != _hash(pass)) return tr('Kata sandi salah.', 'Wrong password.');
    update(() => _signIn(u.first));
    return null;
  }

  Future<String?> register(String n, String e, String pass, [String ph = '']) async {
    if (useFirebase) {
      try {
        final cred = await fbAuth.createUserWithEmailAndPassword(email: e.trim().toLowerCase(), password: pass);
        final u = cred.user!;
        await u.updateDisplayName(n.trim());
        unawaited(u.sendEmailVerification().catchError((_) {}));
        _startUser(u.uid);
        _store = UserStore(u.uid);
        _synced = true; // akun baru: belum ada data cloud
        _pushed = {};
        update(() {
          name = n.trim();
          email = u.email ?? e.trim().toLowerCase();
          phone = ph.trim();
          loggedIn = true;
          notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, tr('Selamat datang di AgroLens!', 'Welcome to AgroLens!'),
              tr('Cek email Anda untuk verifikasi akun', 'Check your email to verify your account'), 'ok', 'plant', DateTime.now(), action: 'profile'));
        });
        return null;
      } catch (err) {
        return authMessage(err);
      }
    }
    final u = {'name': n.trim(), 'email': e.trim().toLowerCase(), 'phone': ph.trim(), 'pass': _hash(pass)};
    update(() {
      users.add(u);
      _signIn(u);
      notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, tr('Selamat datang di AgroLens!', 'Welcome to AgroLens!'),
          tr('Lengkapi profil akun Anda', 'Complete your account profile'), 'ok', 'plant', DateTime.now(), action: 'profile'));
    });
    return null;
  }

  /// Firebase: kirim tautan pemulihan ke email (FR-02). null = berhasil.
  Future<String?> sendPasswordReset(String e) async {
    try {
      await fbAuth.sendPasswordResetEmail(email: e.trim().toLowerCase());
      return null;
    } catch (err) {
      return authMessage(err);
    }
  }

  /// Android: Google Sign-In + Firebase Auth. Web: akun Google simulasi lokal. null = berhasil.
  Future<String?> googleSignIn() async {
    if (useFirebase) {
      try {
        final u = (await signInWithGoogle()).user!;
        _startUser(u.uid);
        await _attach(u.uid, u.displayName, u.email);
        update(() => loggedIn = true);
        return null;
      } catch (e) {
        return authMessage(e);
      }
    }
    const g = {'name': 'Pengguna Google', 'email': 'pengguna.google@gmail.com', 'phone': '', 'pass': ''};
    update(() {
      if (!userExists(g['email']!)) users.add(Map<String, String>.from(g));
      _signIn(g);
    });
    return null;
  }

  void setPassword(String e, String pass) => update(() {
        for (final u in users) {
          if (u['email'] == e.trim().toLowerCase()) u['pass'] = _hash(pass);
        }
      });

  /// Mengembalikan pesan untuk ditampilkan ke pengguna.
  Future<String> saveProfile(String n, String e, String p) async {
    if (useFirebase) {
      final u = fbAuth.currentUser;
      var msg = tr('Profil disimpan', 'Profile saved');
      try {
        if (u != null && n != name) await u.updateDisplayName(n);
        if (u != null && e.toLowerCase() != email) {
          await u.verifyBeforeUpdateEmail(e.toLowerCase());
          msg = tr('Profil disimpan. Email berubah setelah tautan di email baru dikonfirmasi.',
              'Profile saved. The email changes after the link sent to the new email is confirmed.');
        }
      } catch (err) {
        msg = authMessage(err);
      }
      update(() {
        name = n;
        phone = p;
      });
      return msg;
    }
    _saveLocalProfile(n, e, p);
    return tr('Profil disimpan', 'Profile saved');
  }

  void _saveLocalProfile(String n, String e, String p) => update(() {
        for (final u in users) {
          if (u['email'] == email) {
            u['name'] = n;
            u['email'] = e.toLowerCase();
            u['phone'] = p;
          }
        }
        name = n;
        email = e.toLowerCase();
        phone = p;
      });

  Future<void> logout() async {
    await systemNotifier.clear(); // jadwal pengingat & notifikasi di status bar milik akun ini
    if (useFirebase) {
      _sync?.cancel();
      await _pushNow().timeout(const Duration(seconds: 5), onTimeout: () {}); // kirim perubahan terakhir
      await fbAuth.signOut().catchError((_) {});
      await signOutGoogle();
      _clearUserData();
    }
    update(() => loggedIn = false);
  }

  // ---------- fitur ----------
  /// Notifikasi dalam aplikasi (FR-51). Bila aplikasi sedang di latar belakang, juga muncul di
  /// status bar HP; [key] menyatukan notifikasi yang sama (mis. peringatan sensor dari server).
  void notify(String title, String sub, String level, String icon, {String action = '', NotifKey? key}) {
    update(() => notifs.insert(0, NotifItem(DateTime.now().microsecondsSinceEpoch, title, sub, level, icon, DateTime.now(), action: action)));
    unawaited(systemNotifier.show(title, sub, level: level, action: action, key: key));
  }

  /// Menghapus notifikasi dalam aplikasi menurut id; di server ikut terhapus saat sinkron. Notifikasi di
  /// status bar dan jadwal pengingat tidak disentuh.
  void deleteNotifs(Set<int> ids) {
    if (ids.isEmpty || !notifs.any((n) => ids.contains(n.id))) return;
    update(() => notifs.removeWhere((n) => ids.contains(n.id)));
  }

  /// Menghapus percakapan Ask AgroLens menurut id; di server ikut terhapus saat sinkron.
  void deleteThreads(Set<String> ids) {
    if (ids.isEmpty || !threads.any((t) => ids.contains(t.id))) return;
    update(() => threads.removeWhere((t) => ids.contains(t.id)));
  }

  /// Mengubah preferensi notifikasi (FR-48) dan menyesuaikan jadwal pengingat di HP.
  void setNotif(String key, bool on) {
    update(() => notif[key] = on);
    checkReminders();
  }

  void setDevice(Device d, bool on) {
    update(() => d.on = on);
    notify(on ? tr('Perangkat IoT terhubung kembali', 'IoT device reconnected') : tr('Perangkat IoT terputus', 'IoT device disconnected'),
        on ? tr('${deviceName(d)} kembali diperbarui', '${deviceName(d)} is updating again') : tr('Periksa daya dan koneksi Wi-Fi', 'Check the power and Wi-Fi connection'),
        on ? 'ok' : 'alert', on ? 'wifi' : 'wifioff', action: 'devices', key: deviceKey);
  }

  /// Mengaktifkan kembali sensor & berlangganan ulang data cloud (NFR-08: mekanisme coba lagi).
  void reconnectDevices() {
    final off = devices.where((d) => !d.on).toList();
    if (off.isEmpty) {
      startSensors();
      return;
    }
    update(() {
      for (final d in off) {
        d.on = true;
      }
    });
    notify(tr('Perangkat IoT terhubung kembali', 'IoT device reconnected'), tr('Data sensor kembali diperbarui', 'Sensor data is updating again'), 'ok', 'wifi',
        action: 'devices', key: deviceKey);
  }

  void checkSensors(SensorData d) {
    for (final s in sensorSpecs) {
      if (!sensorOn(s.key)) {
        _active.remove(s.key);
        continue;
      }
      final v = d.of(s.key);
      final out = sensorOutOfRange(s, v, wasOut: _active.contains(s.key));
      final txt = '${s.label} ${sv(s.key, v)}';
      if (out && _active.add(s.key) && notif['Sensor di luar batas ideal']!) {
        notify(tr('$txt, ${v < s.lo ? "di bawah" : "di atas"}', '$txt, ${v < s.lo ? "below" : "above"}'), tr('batas ideal ${s.ideal}', 'the ideal range ${s.ideal}'), 'warn',
            s.key == 'ph' ? 'ph' : (s.key == 'temp' ? 'temp' : 'drop'), action: 'monitor', key: sensorKey(s.key));
      } else if (!out && _active.remove(s.key)) {
        notify(tr('$txt kembali', '$txt back to'), 'Optimal', 'ok', s.key == 'ph' ? 'ph' : (s.key == 'temp' ? 'temp' : 'drop'),
            action: 'monitor', key: sensorKey(s.key));
      }
    }
  }

  /// Menyimpan sesi pemeriksaan + snapshot data sensor saat itu (FR-33, FR-36).
  /// Hasil ML: status mengikuti Plant Health Model (terindikasi -> gangguan, waspada -> pantau).
  ScanRecord addScan(ScanResult r, DateTime started, {String? model, String? source}) {
    final s = sensorNotifier.value;
    final status = switch (r.phmStatus) {
      'terindikasi' => 'gangguan',
      'waspada' => 'pantau',
      'sehat' => r.health >= 90 ? 'baik' : 'normal',
      _ => r.pest ? 'gangguan' : (r.health >= 90 ? 'baik' : (r.health >= 80 ? 'normal' : 'pantau')),
    };
    // PHM v5: nilai sensor yang disimpan = yang terbaca & aktif saja (tanpa angka bawaan).
    final av = availableSensors;
    final hasData = sensorTime.value != null;
    double? v(String k, double x) => r.sensorValues != null ? r.sensorValues![k] : (hasData && av.contains(k) && s.has(k) ? x : null);
    final rec = ScanRecord(time: DateTime.now(), started: started, title: r.title ?? tr('Scan padi – ${r.phase.toLowerCase()}', 'Rice scan – ${r.phase.toLowerCase()}'), status: status, note: r.note, score: r.health, maturity: r.maturity, spot: r.spot, pest: r.pest,
        temp: v('temp', s.temp), hum: v('hum', s.hum), ph: v('ph', s.ph), soil: v('soil', s.soil),
        label: r.label, advice: r.advice, conf: r.conf, level: r.level, dets: r.detections, model: model ?? activeModelVersion, sensorAt: hasData ? sensorTime.value : null, source: source,
        term: r.term, risk: r.risk, phase: r.cropPhase, hst: r.hst, variety: r.variety, sensorFreshness: r.sensorFreshness, sensorQuality: r.sensorQuality);
    update(() => records.insert(0, rec));
    if ((status == 'gangguan' || status == 'pantau') && notif['Peringatan hama'] != false) {
      notify(tr('Kesehatan padi: Perlu Perhatian.', 'Rice health: Needs Attention.'), r.title ?? tr('Lakukan Scan untuk cek visual', 'Run a Scan for a visual check'),
          status == 'gangguan' ? 'alert' : 'warn', 'plant', action: 'scan');
    }
    checkReminders(); // sudah scan hari ini: pengingat scan hari ini tidak perlu berbunyi
    return rec;
  }

  void saveThread(ChatThread t) => update(() {
        if (!threads.contains(t)) threads.insert(0, t);
      });

  // ---------- Lahan (ERD entitas Lahan) ----------
  /// Menambah atau mengubah lahan. Lahan pertama otomatis menjadi lahan aktif.
  void saveLand(Land l) {
    update(() {
      final i = lands.indexWhere((x) => x.id == l.id);
      if (i < 0) {
        lands.add(l);
      } else {
        lands[i] = l;
      }
      activeLandId ??= l.id;
    });
    checkReminders();
  }

  void deleteLand(String id) => update(() {
        lands.removeWhere((l) => l.id == id);
        if (activeLandId == id) activeLandId = lands.isEmpty ? null : lands.first.id;
      });

  void setActiveLand(String id) {
    update(() => activeLandId = id);
    checkReminders();
  }

  // ---------- Pengingat (preferensi notifikasi FR-48, notifikasi dalam aplikasi FR-51) ----------
  /// "Pengingat scan harian": sekali sehari (mulai pukul 07.00) bila belum ada pemeriksaan hari ini.
  /// "Jadwal panen": saat perkiraan panen lahan aktif tinggal 14 hari, 7 hari, dan ketika tiba.
  void checkReminders([DateTime? at]) {
    final p = _p;
    if (p == null || !loggedIn || (_store != null && !_synced)) return;
    final now = at ?? DateTime.now();
    final today = dateKey(now);
    if (notif['Pengingat scan harian'] == true && now.hour >= kReminderHour && !records.any((r) => sameDay(r.time, now)) && p.getString('remind_scan') != today) {
      p.setString('remind_scan', today);
      notify(_scanReminderTitle, _scanReminderBody, 'warn', 'plant', action: 'scan', key: scanReminderKey(now));
    }
    final l = land, left = l?.daysToHarvest(now);
    if (notif['Jadwal panen'] == true && l != null && left != null) {
      const marks = [14, 7, 0];
      final hit = marks.where((m) => left <= m).toList();
      if (hit.isNotEmpty) {
        final m = hit.last; // tahap terdekat yang sudah tercapai
        // umur panen ikut dalam kunci: bila umur varietas diubah, pengingat dihitung ulang
        final id = '${l.id}|${dateKey(l.plant!)}${l.harvestDays == kHarvestDays ? '' : '|${l.harvestDays}'}';
        final key = '$id|$m';
        final sent = p.getStringList('remind_harvest') ?? const <String>[];
        if (!sent.contains(key)) {
          p.setStringList('remind_harvest', [...sent, for (final x in hit) '$id|$x']);
          notify(_harvestTitle(l, left), _harvestBody(l), left <= 0 ? 'alert' : 'ok', 'plant', action: 'monitor', key: harvestKey(m));
        }
      }
    }
    unawaited(systemNotifier.schedule(plannedReminders(now)));
  }

  String get _scanReminderTitle => tr('Pengingat scan harian', 'Daily scan reminder');
  String get _scanReminderBody =>
      tr('Belum ada pemeriksaan hari ini. Lakukan Scan untuk memantau padi.', 'No inspection yet today. Run a Scan to monitor your rice.');
  String _harvestTitle(Land l, int left) => left <= 0
      ? tr('Perkiraan masa panen ${l.name} telah tiba', 'Estimated harvest time for ${l.name} has arrived')
      : tr('Jadwal panen ${l.name}: ±$left hari lagi', 'Harvest schedule for ${l.name}: ±$left days left');
  String _harvestBody(Land l) => tr('Dihitung dari tanggal tanam ${fmtDate(l.plant!)} (umur panen ±${l.harvestDays} hari)',
      'Calculated from the planting date ${fmtDate(l.plant!)} (harvest age ±${l.harvestDays} days)');

  /// Pengingat yang dijadwalkan ke Android agar tetap muncul walaupun aplikasi ditutup:
  /// scan harian 7 hari ke depan (pukul 07.00) dan H-14 / H-7 / hari panen lahan aktif.
  List<PlannedNotif> plannedReminders(DateTime now) {
    if (!loggedIn) return const [];
    final out = <PlannedNotif>[];
    if (notif['Pengingat scan harian'] == true) {
      final scanned = records.any((r) => sameDay(r.time, now));
      for (final t in scanReminderTimes(now, scannedToday: scanned)) {
        out.add(PlannedNotif(scanReminderKey(t), t, _scanReminderTitle, _scanReminderBody, 'scan'));
      }
    }
    final l = land;
    if (notif['Jadwal panen'] == true && l != null && l.plant != null) {
      for (final (m, t) in harvestReminderTimes(l.plant!, now, harvestDays: l.harvestDays)) {
        out.add(PlannedNotif(harvestKey(m), t, _harvestTitle(l, m), _harvestBody(l), 'monitor'));
      }
    }
    return out;
  }
}

final AppState app = AppState();

final List<StreamSubscription> _sensorSubs = [];

/// Penjelasan error baca data alat dalam Bahasa Indonesia.
String _sensorErrorText(Object e) {
  final code = e is FirebaseException ? e.code : '';
  if (code == 'permission-denied' || e.toString().contains('permission')) {
    // Sejak aturan userDevices, data alat hanya bisa dibaca akun yang dihubungkan ke alat itu (docs/firebase.md).
    return tr('Akun ini belum terhubung ke alat $deviceId. Minta pengelola menambahkan userDevices/<UID akun>/$deviceId = true di Firebase Console, lalu tekan Coba lagi.',
        'This account is not linked to device $deviceId yet. Ask the administrator to add userDevices/<account UID>/$deviceId = true in the Firebase Console, then tap Try again.');
  }
  return tr('Data alat gagal dibaca: $e', 'Failed to read device data: $e');
}

void _onSensorError(Object e) {
  debugPrint('AgroLens SENSOR ERROR: $e');
  app.sensorError = _sensorErrorText(e);
  app.refresh();
}

Timer? _envTimer;

/// Ringkasan riwayat sensor 24 jam untuk PHM v5 (rhJam90, rhJam85, suhu rata-rata, tanah minimum, sensor macet).
Future<void> refreshEnvSummary() async {
  final h = await sensorService.history24();
  final now = DateTime.now();
  final av = app.availableSensors;
  double? val(SensorData d, String k, double x) => av.contains(k) && d.has(k) ? x : null;
  envSummaryNotifier.value = h.isEmpty
      ? null
      : summarize24([
          for (final (d, t) in h)
            EnvSample(t, temp: val(d, 'temp', d.temp), hum: val(d, 'hum', d.hum), ph: val(d, 'ph', d.ph), soil: val(d, 'soil', d.soil)),
        ], now);
}

/// Berlangganan data sensor & status perangkat. Dipanggil ulang oleh tombol "Coba lagi".
void startSensors() {
  app.sensorError = null;
  _envTimer?.cancel();
  unawaited(refreshEnvSummary());
  _envTimer = Timer.periodic(const Duration(minutes: 10), (_) => unawaited(refreshEnvSummary()));
  for (final s in _sensorSubs) {
    s.cancel();
  }
  _sensorSubs
    ..clear()
    ..add(sensorService.watch().listen((r) {
      final (d, t) = r;
      app.sensorError = null;
      if (app.activeDevices == 0) return; // semua sensor dinonaktifkan pengguna
      if (!sensorTimeValid(t, serverNow())) {
        app.sensorError = tr('Waktu data alat lebih maju dari jam HP. Periksa jam alat IoT (NTP) dan jam HP; data ini tidak dipakai.',
            'The device data time is ahead of the phone clock. Check the IoT device clock (NTP) and the phone clock; this data is not used.');
        app.refresh();
        return;
      }
      if (sensorTime.value != null && !t.isAfter(sensorTime.value!)) return; // bukan data baru
      sensorNotifier.value = d;
      sensorTime.value = t;
      sensorLog.add(r);
      if (sensorLog.length > 40) sensorLog.removeAt(0);
      app.checkSensors(d);
      app.refresh();
    }, onError: _onSensorError))
    ..add(sensorService.online().distinct().listen((on) {
      final was = app.deviceOnline;
      app.deviceOnline = on;
      app.refresh();
      if (was && !on && sensorTime.value != null) {
        app.notify(tr('Perangkat IoT terputus', 'IoT device disconnected'),
            tr('Data sensor tidak diperbarui. Periksa daya dan Wi-Fi', 'Sensor data is not updating. Check the power and Wi-Fi'), 'alert', 'wifioff',
            action: 'devices', key: deviceKey);
      } else if (!was && on) {
        app.notify(tr('Perangkat IoT terhubung kembali', 'IoT device reconnected'), tr('Data sensor kembali diperbarui', 'Sensor data is updating again'), 'ok',
            'wifi', action: 'devices', key: deviceKey);
      }
    }, onError: (_) {}));
  // Riwayat digabung dengan data live (bukan hanya saat log kosong): data `latest` biasanya
  // sudah tiba lebih dulu, sehingga grafik dulu tertahan di satu titik.
  sensorService.history().then((h) {
    final known = {for (final r in sensorLog) r.$2};
    final add = h.where((r) => !known.contains(r.$2)).toList();
    if (add.isEmpty) return;
    sensorLog
      ..addAll(add)
      ..sort((a, b) => a.$2.compareTo(b.$2));
    if (sensorLog.length > 40) sensorLog.removeRange(0, sensorLog.length - 40);
    app.refresh();
  });
}
