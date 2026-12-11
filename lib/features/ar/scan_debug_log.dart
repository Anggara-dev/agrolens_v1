// Log uji Scan AR (AGRO_SCAN_LOG): baris hasil tiap frame + JPEG frame yang dianalisis, disimpan di
// Android/data/<paket>/files/agroscan/<waktu>/ agar dapat diambil dengan `adb pull` dan diuji ulang di laptop.
// Web tidak punya dart:io, jadi memakai stub yang tidak melakukan apa-apa.
export 'scan_debug_log_stub.dart' if (dart.library.io) 'scan_debug_log_io.dart';
