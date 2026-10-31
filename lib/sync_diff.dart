// Sinkron data pengguna ke Realtime Database per item (bukan menulis ulang seluruh node).
// Dulu setiap perubahan mengirim SEMUA riwayat, notifikasi, dan chat, dan `update({'records': ...})`
// mengganti node records seluruhnya sehingga data dari perangkat lain bisa tertimpa (NFR-15).
// Sekarang hanya path yang berubah yang dikirim; item yang dihapus dikirim sebagai null.
import 'dart:convert';

/// JSON dengan urutan kunci tetap, agar data yang sama selalu menghasilkan teks yang sama.
String canonicalJson(Object? v) => jsonEncode(_canon(v));

Object? _canon(Object? v) {
  if (v is Map) {
    final m = {for (final e in v.entries) e.key.toString(): e.value};
    final keys = m.keys.toList()..sort();
    return {for (final k in keys) k: _canon(m[k])};
  }
  if (v is List) return [for (final e in v) _canon(e)];
  if (v is double && v == v.roundToDouble() && v.abs() < 1e15) return v.toInt(); // 28.0 == 28 (RTDB)
  return v;
}

/// Peta path -> nilai yang perlu dikirim lewat `ref.update()`: path baru/berubah berisi nilai,
/// path yang hilang berisi null (dihapus di server).
Map<String, Object?> diffUpdates(Map<String, Object?> pushed, Map<String, Object?> next) {
  final out = <String, Object?>{};
  next.forEach((path, value) {
    if (value == null) {
      if (pushed[path] != null) out[path] = null;
    } else if (!pushed.containsKey(path) || canonicalJson(pushed[path]) != canonicalJson(value)) {
      out[path] = value;
    }
  });
  for (final path in pushed.keys) {
    if (!next.containsKey(path) && pushed[path] != null) out[path] = null;
  }
  return out;
}

/// Meratakan node pengguna dari server menjadi path per item, untuk titik awal [diffUpdates].
/// [collections] = node yang berisi banyak item (records, notifs, threads, lands).
Map<String, Object?> flattenUserNode(Map<String, dynamic>? remote, {Set<String> collections = const {'records', 'notifs', 'threads', 'lands'}}) {
  final out = <String, Object?>{};
  if (remote == null) return out;
  remote.forEach((k, v) {
    if (collections.contains(k)) {
      if (v is Map) {
        v.forEach((id, item) => out['$k/$id'] = item);
      } else if (v is List) {
        for (var i = 0; i < v.length; i++) {
          if (v[i] != null) out['$k/$i'] = v[i];
        }
      }
    } else {
      out[k] = v;
    }
  });
  return out;
}
