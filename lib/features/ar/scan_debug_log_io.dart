import 'dart:io';
import 'dart:typed_data';

/// Menyimpan log uji Scan AR ke [path]: `log.txt` (satu baris per frame/hasil) dan `f<seq>.jpg`.
class ScanDebugLog {
  final Directory? _dir;
  final RandomAccessFile? _log;
  ScanDebugLog._(this._dir, this._log);

  /// [base] = folder file aplikasi (ArChannel.debugDir); null = log hanya ke logcat.
  static Future<ScanDebugLog> open(String? base) async {
    if (base == null) return ScanDebugLog._(null, null);
    try {
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      final d = await Directory('$base/agroscan/$stamp').create(recursive: true);
      return ScanDebugLog._(d, File('${d.path}/log.txt').openSync(mode: FileMode.append));
    } catch (_) {
      return ScanDebugLog._(null, null);
    }
  }

  String? get path => _dir?.path;

  /// Tulis langsung (sinkron, baris pendek) agar log dapat dibaca adb saat Scan AR masih berjalan.
  void line(String s) {
    try {
      _log?.writeStringSync('${DateTime.now().toIso8601String()} $s\n');
    } catch (_) {}
  }

  void frame(int seq, Uint8List jpg) {
    final d = _dir;
    if (d == null) return;
    File('${d.path}/f$seq.jpg').writeAsBytes(jpg).ignore();
  }

  void close() {
    try {
      _log?.closeSync();
    } catch (_) {}
  }
}
