import 'dart:typed_data';

/// Pengganti untuk platform tanpa dart:io (web): tidak menyimpan apa pun.
class ScanDebugLog {
  static Future<ScanDebugLog> open(String? base) async => ScanDebugLog();
  String? get path => null;
  void line(String s) {}
  void frame(int seq, Uint8List jpg) {}
  void close() {}
}
