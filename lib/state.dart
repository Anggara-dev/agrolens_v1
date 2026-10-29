import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud.dart';
import 'data.dart';
import 'ml/detection.dart';

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
String two(int n) => n.toString().padLeft(2, '0');
String fmtDate(DateTime d) => '${d.day} ${_mon[d.month - 1]} ${d.year}';
String fmtHm(DateTime d) => '${two(d.hour)}.${two(d.minute)}';
String fmtTime(DateTime d) => '${fmtHm(d)} WIB';
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String relTime(DateTime t) {
  final n = DateTime.now();
  if (sameDay(t, n)) return fmtHm(t);
  if (sameDay(t, n.subtract(const Duration(days: 1)))) return 'Kemarin';
  return '${t.day} ${_mon[t.month - 1]}';
}

class ScanRecord {
  final DateTime time;
  final String title, status, note;
  final int score, maturity, spot;
  final bool pest;
  final double temp, hum, ph, soil;
  final DateTime? started; // Waktu_Mulai_Deteksi; [time] = Waktu_Validasi (ERD)
  final String model; // versi model CV/PHM (NFR-17)
  final String? label, advice; // hasil ML: kelas penyakit & rekomendasi Plant Health Model
  final List<Detection> dets; // kotak deteksi YOLO (0..1), untuk digambar di atas gambar riwayat
  const ScanRecord({
    required this.time, required this.title, required this.status, required this.note,
    required this.score, required this.maturity, required this.pest,
    this.spot = 88, this.temp = 28, this.hum = 74, this.ph = 6.4, this.soil = 62, this.started, this.model = modelVersion,
    this.label, this.advice, this.dets = const [],
  });
  double? get validSec => started == null ? null : time.difference(started!).inMilliseconds / 1000;
  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(), 'ts': started?.toIso8601String(), 'model': model, 'title': title, 'status': status, 'note': note, 'score': score, 'mat': maturity, 'spot': spot, 'pest': pest, 'temp': temp, 'hum': hum, 'ph': ph, 'soil': soil,
        if (label != null) 'label': label,
        if (advice != null) 'advice': advice,
        if (dets.isNotEmpty) 'dets': [for (final d in dets) {'l': d.label, 'c': d.conf, 'b': [d.x1, d.y1, d.x2, d.y2]}],
      };
  factory ScanRecord.fromJson(Map<String, dynamic> j) => ScanRecord(
        time: DateTime.parse(j['t']), started: j['ts'] == null ? null : DateTime.parse(j['ts']), model: (j['model'] ?? modelVersion) as String,
        title: j['title'], status: j['status'], note: j['note'], score: j['score'], maturity: j['mat'], pest: j['pest'],
        spot: (j['spot'] ?? 88) as int, temp: (j['temp'] as num).toDouble(), hum: ((j['hum'] ?? 74) as num).toDouble(), ph: (j['ph'] as num).toDouble(), soil: (j['soil'] as num).toDouble(),
        label: j['label'] as String?, advice: j['advice'] as String?, dets: _decDets(j['dets']));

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
  String name = '404 not Found', email = '404notfound@gmail.com', phone = '', lang = 'Bahasa Indonesia';
  DateTime plantDate = DateTime.now().subtract(const Duration(days: 100));
  final Map<String, bool> notif = {'Peringatan hama': true, 'Sensor di luar batas ideal': true, 'Jadwal panen': true, 'Pengingat scan harian': false};
  final List<Device> devices = [
    Device('Sensor Suhu Udara', 'DHT22', 'temp', true),
    Device('Sensor Kelembapan Udara', 'DHT22', 'hum', true),
    Device('Sensor pH Tanah', 'pH probe', 'ph', true),
    Device('Sensor Kelembapan Tanah', 'Soil Moisture + Probe', 'soil', true),
  ];
  List<ScanRecord> records = [];
  List<NotifItem> notifs = [];
  List<ChatThread> threads = [];
  List<Map<String, String>> users = [];
  final Set<String> _active = {};
  SharedPreferences? _p;
  UserStore? _store; // users/{uid} di Realtime Database; null = mode lokal / belum masuk
  bool _synced = false; // true setelah data cloud dimuat; sebelum itu jangan menimpa cloud
  bool _deniedShown = false;
  Timer? _sync;

  int get daysSincePlanting => cl(DateTime.now().difference(plantDate).inDays, 0, 110);
  int get activeDevices => devices.where((d) => d.on).length;
  bool get iotOnline => activeDevices > 0 && deviceOnline;

  /// Sensor tersedia bila diaktifkan pengguna dan sudah pernah mengirim data.
  bool sensorOn(String key) => sensorTime.value != null && devices.any((d) => d.key == key && d.on);
  Set<String> get availableSensors => {for (final s in sensorSpecs) if (sensorOn(s.key)) s.key};

  /// Data dianggap terkini bila dibaca kurang dari [offlineAfter] lalu (NFR-09).
  bool get sensorFresh {
    final t = sensorTime.value;
    return iotOnline && t != null && DateTime.now().difference(t) < offlineAfter;
  }
  ScanRecord? get latest => records.isEmpty ? null : records.first;
  int get unreadNotif => notifs.where((n) => !n.read).length;
  int get unreadChat => threads.where((t) => t.unread).length;
  ScanResult get lastResult {
    final r = latest;
    return r == null ? const ScanResult(87, 90, false, 'Bulir menguning merata (±90%).') : ScanResult(r.score, r.maturity, r.pest, r.note, spot: r.spot);
  }

  String temp(num c) => metric ? '${c.round()}°C' : '${(c * 9 / 5 + 32).round()}°F';
  String sv(String key, double v) => switch (key) {
        'temp' => metric ? '${v.round()} °C' : '${(v * 9 / 5 + 32).round()} °F',
        'ph' => v.toStringAsFixed(1).replaceAll('.', ','),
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
  Future<void> load() async {
    final p = _p = await SharedPreferences.getInstance();
    loggedIn = p.getBool('loggedIn') ?? false;
    metric = p.getBool('metric') ?? true;
    name = p.getString('name') ?? name;
    email = p.getString('email') ?? email;
    phone = p.getString('phone') ?? phone;
    lang = p.getString('lang') ?? lang;
    final pd = p.getString('plant');
    if (pd != null) plantDate = DateTime.parse(pd);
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
    final u = p.getString('users');
    users = u == null
        ? [{'name': '404 not Found', 'email': '404notfound@gmail.com', 'phone': '', 'pass': _hash('agrolens123')}]
        : (jsonDecode(u) as List).map((e) => Map<String, String>.from(e as Map)).toList();
    if (useFirebase) {
      // Sesi Firebase tersimpan di perangkat; data cloud dimuat di latar agar aplikasi cepat terbuka.
      final user = fbAuth.currentUser;
      loggedIn = user != null;
      if (user != null) unawaited(_attach(user.uid, user.displayName, user.email));
    }
    _save();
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
        notify('Data akun gagal dimuat dari cloud', 'Akses ditolak: publish database.rules.json di Firebase Console', 'alert', 'wifioff');
      }
      Timer(const Duration(seconds: 15), () {
        if (_store == store && !_synced) _attach(uid, displayName, mail);
      });
      return;
    }
    if (_store != store) return;
    _synced = true;
    final prof = remote?['profile'];
    name = (prof is Map ? prof['name'] as String? : null) ?? displayName ?? mail?.split('@').first ?? 'Petani AgroLens';
    email = (mail ?? (prof is Map ? prof['email'] as String? : null) ?? '').toLowerCase();
    phone = (prof is Map ? prof['phone'] as String? : null) ?? '';
    records = nodeList(remote?['records']).map(ScanRecord.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    notifs = nodeList(remote?['notifs']).map(NotifItem.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    threads = nodeList(remote?['threads']).map(ChatThread.fromJson).toList()..sort((a, b) => b.time.compareTo(a.time));
    if (remote == null) {
      notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, 'Selamat datang di AgroLens!', 'Lengkapi profil akun Anda', 'ok', 'plant', DateTime.now(), action: 'profile'));
    }
    update(() {});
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
    await st
        .save(
          profile: {'name': name, 'email': email, 'phone': phone},
          records: {for (final r in records) '${r.time.millisecondsSinceEpoch}': r.toJson()},
          notifs: {for (final n in notifs.take(100)) '${n.id}': n.toJson()},
          threads: {for (final t in threads) t.id: t.toJson()},
        )
        .catchError((_) {});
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
    p.setString('plant', plantDate.toIso8601String());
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
        ScanRecord(time: _d(0, 6, 0), title: 'Scan daun rutin', score: 92, status: 'normal', maturity: 88, pest: false, spot: 88, note: 'Kondisi membaik dibanding kemarin.'),
        ScanRecord(time: _d(1, 6, 0), title: 'Scan daun – bercak ringan', score: 88, status: 'pantau', maturity: 85, pest: false, spot: 70, note: 'Bercak ringan terdeteksi.'),
        ScanRecord(time: _d(6, 6, 0), title: 'Scan daun – sehat', score: 95, status: 'baik', maturity: 70, pest: false, spot: 96, note: 'Tanaman sehat.'),
        ScanRecord(time: _d(12, 6, 0), title: 'Deteksi hama – wereng coklat', score: 71, status: 'gangguan', maturity: 55, pest: true, spot: 52, note: 'Terindikasi wereng coklat.'),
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
      if (!k.contains('@')) return 'Masuk memakai email yang terdaftar.';
      try {
        final cred = await fbAuth.signInWithEmailAndPassword(email: k, password: pass);
        final u = cred.user!;
        _clearUserData();
        await _attach(u.uid, u.displayName, u.email);
        update(() => loggedIn = true);
        return null;
      } catch (e) {
        return authMessage(e);
      }
    }
    final u = users.where((u) => u['email'] == k || (u['phone']!.isNotEmpty && u['phone'] == k)).toList();
    if (u.isEmpty) return 'Akun tidak ditemukan.';
    if (u.first['pass'] != _hash(pass)) return 'Kata sandi salah.';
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
        _clearUserData();
        _store = UserStore(u.uid);
        _synced = true; // akun baru: belum ada data cloud
        update(() {
          name = n.trim();
          email = u.email ?? e.trim().toLowerCase();
          phone = ph.trim();
          loggedIn = true;
          notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, 'Selamat datang di AgroLens!', 'Cek email Anda untuk verifikasi akun', 'ok', 'plant', DateTime.now(), action: 'profile'));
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
      notifs.insert(0, NotifItem(DateTime.now().millisecondsSinceEpoch, 'Selamat datang di AgroLens!', 'Lengkapi profil akun Anda', 'ok', 'plant', DateTime.now(), action: 'profile'));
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
        _clearUserData();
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
      var msg = 'Profil disimpan';
      try {
        if (u != null && n != name) await u.updateDisplayName(n);
        if (u != null && e.toLowerCase() != email) {
          await u.verifyBeforeUpdateEmail(e.toLowerCase());
          msg = 'Profil disimpan. Email berubah setelah tautan di email baru dikonfirmasi.';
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
    return 'Profil disimpan';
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
  void notify(String title, String sub, String level, String icon, {String action = ''}) =>
      update(() => notifs.insert(0, NotifItem(DateTime.now().microsecondsSinceEpoch, title, sub, level, icon, DateTime.now(), action: action)));

  void setDevice(Device d, bool on) {
    update(() => d.on = on);
    notify(on ? 'Perangkat IoT terhubung kembali' : 'Perangkat IoT terputus', on ? '${d.name} kembali diperbarui' : 'Periksa daya dan koneksi Wi-Fi', on ? 'ok' : 'alert', on ? 'wifi' : 'wifioff', action: 'devices');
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
    notify('Perangkat IoT terhubung kembali', 'Data sensor kembali diperbarui', 'ok', 'wifi', action: 'devices');
  }

  void checkSensors(SensorData d) {
    for (final s in sensorSpecs) {
      if (!sensorOn(s.key)) {
        _active.remove(s.key);
        continue;
      }
      final v = d.of(s.key);
      final out = !s.ok(v);
      final txt = '${s.label} ${sv(s.key, v)}';
      if (out && _active.add(s.key) && notif['Sensor di luar batas ideal']!) {
        notify('$txt, ${v < s.lo ? "di bawah" : "di atas"}', 'batas ideal ${s.ideal}', 'warn', s.key == 'ph' ? 'ph' : (s.key == 'temp' ? 'temp' : 'drop'), action: 'monitor');
      } else if (!out && _active.remove(s.key)) {
        notify('$txt kembali', 'Optimal', 'ok', s.key == 'ph' ? 'ph' : (s.key == 'temp' ? 'temp' : 'drop'), action: 'monitor');
      }
    }
  }

  /// Menyimpan sesi pemeriksaan + snapshot data sensor saat itu (FR-33, FR-36).
  /// Hasil ML: status mengikuti Plant Health Model (terindikasi -> gangguan, waspada -> pantau).
  ScanRecord addScan(ScanResult r, DateTime started) {
    final s = sensorNotifier.value;
    final status = switch (r.phmStatus) {
      'terindikasi' => 'gangguan',
      'waspada' => 'pantau',
      'sehat' => r.health >= 90 ? 'baik' : 'normal',
      _ => r.pest ? 'gangguan' : (r.health >= 90 ? 'baik' : (r.health >= 80 ? 'normal' : 'pantau')),
    };
    final rec = ScanRecord(time: DateTime.now(), started: started, title: r.title ?? 'Scan padi – ${r.phase.toLowerCase()}', status: status, note: r.note, score: r.health, maturity: r.maturity, spot: r.spot, pest: r.pest, temp: s.temp, hum: s.hum, ph: s.ph, soil: s.soil, label: r.label, advice: r.advice, dets: r.detections);
    update(() => records.insert(0, rec));
    if (status == 'gangguan' || status == 'pantau') {
      notify('Kesehatan padi: Perlu Perhatian.', r.title ?? 'Lakukan Scan untuk cek visual', status == 'gangguan' ? 'alert' : 'warn', 'plant', action: 'scan');
    }
    return rec;
  }

  void saveThread(ChatThread t) => update(() {
        if (!threads.contains(t)) threads.insert(0, t);
      });
}

final AppState app = AppState();

final List<StreamSubscription> _sensorSubs = [];

/// Berlangganan data sensor & status perangkat. Dipanggil ulang oleh tombol "Coba lagi".
void startSensors() {
  for (final s in _sensorSubs) {
    s.cancel();
  }
  _sensorSubs
    ..clear()
    ..add(sensorService.watch().listen((r) {
      final (d, t) = r;
      if (app.activeDevices == 0) return; // semua sensor dinonaktifkan pengguna
      if (sensorTime.value != null && !t.isAfter(sensorTime.value!)) return; // bukan data baru
      sensorNotifier.value = d;
      sensorTime.value = t;
      sensorLog.add(r);
      if (sensorLog.length > 40) sensorLog.removeAt(0);
      app.checkSensors(d);
      app.refresh();
    }, onError: (_) {}))
    ..add(sensorService.online().distinct().listen((on) {
      final was = app.deviceOnline;
      app.deviceOnline = on;
      app.refresh();
      if (was && !on && sensorTime.value != null) {
        app.notify('Perangkat IoT terputus', 'Data sensor tidak diperbarui. Periksa daya dan Wi-Fi', 'alert', 'wifioff', action: 'devices');
      } else if (!was && on) {
        app.notify('Perangkat IoT terhubung kembali', 'Data sensor kembali diperbarui', 'ok', 'wifi', action: 'devices');
      }
    }, onError: (_) {}));
  if (sensorLog.isEmpty) {
    sensorService.history().then((h) {
      if (sensorLog.isEmpty && h.isNotEmpty) {
        sensorLog.addAll(h.length > 40 ? h.sublist(h.length - 40) : h);
        app.refresh();
      }
    });
  }
}
