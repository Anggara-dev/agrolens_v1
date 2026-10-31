// Pengganti untuk web (tanpa dart:io): versi web memakai alur kode lokal (demo), bukan server.
Future<(int, String)> postJson(Uri url, Map<String, Object?> body, Duration timeout) async =>
    throw UnsupportedError('Pemulihan kata sandi lewat server hanya tersedia di Android.');
