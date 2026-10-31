// Pengirim HTTP untuk Android (dart:io). Dipilih lewat impor bersyarat di password_reset_service.dart.
import 'dart:convert';
import 'dart:io';

/// POST JSON -> (status HTTP, isi respons). Melempar SocketException/TimeoutException bila jaringan gagal.
Future<(int, String)> postJson(Uri url, Map<String, Object?> body, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.postUrl(url).timeout(timeout);
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(timeout);
    final text = await res.transform(utf8.decoder).join().timeout(timeout);
    return (res.statusCode, text);
  } finally {
    client.close(force: true);
  }
}
