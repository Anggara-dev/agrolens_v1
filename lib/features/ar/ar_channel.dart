// Jembatan Dart <-> ARCore (Kotlin: android/.../ar/ArBridge.kt, ArScanView.kt).
// AR hanya media visualisasi hasil analisis; diagnosis tetap dari Computer Vision (FR-36).
import 'dart:async';

import 'package:flutter/services.dart';

/// Posisi satu Anchor di layar (piksel tampilan native), dikirim ±30 kali/detik.
class ArAnchorPos {
  final String id;
  final double x, y; // piksel tampilan native
  final bool onScreen;
  final double distance; // meter dari kamera
  final String state; // TRACKING | PAUSED | STOPPED
  /// Sudut putar kartu (radian, sumbu tegak) dari arah hadap saat label dipasang ke arah kamera sekarang.
  /// 0 = dilihat dari depan; positif = pengguna bergeser ke kanan tanaman.
  final double yaw;
  const ArAnchorPos(this.id, this.x, this.y, this.onScreen, this.distance, this.state, {this.yaw = 0});
}

class ArAnchorFrame {
  final double viewW, viewH; // ukuran tampilan native (piksel)
  final List<ArAnchorPos> items;
  const ArAnchorFrame(this.viewW, this.viewH, this.items);

  static ArAnchorFrame parse(Map<Object?, Object?> e) => ArAnchorFrame((e['w'] as num).toDouble(), (e['h'] as num).toDouble(), [
    for (final o in (e['items'] as List? ?? const []))
      if (o is Map)
        ArAnchorPos(
          o['id'] as String,
          (o['x'] as num).toDouble(),
          (o['y'] as num).toDouble(),
          o['on'] == true,
          (o['dist'] as num).toDouble(),
          o['state'] as String? ?? '',
          yaw: (o['yaw'] as num?)?.toDouble() ?? 0,
        ),
  ]);
}

class ArPlaceResult {
  final bool ok;
  final String? method; // depth | plane | point | instant
  final double? distance;
  final String? reason; // tracking | no_image | no_hit
  /// Titik jatuh di dekat Anchor yang sudah ada (tanaman yang sama): id Anchor itu, tidak ada Anchor baru.
  final String? merged;
  const ArPlaceResult({required this.ok, this.method, this.distance, this.reason, this.merged});
}

class ArChannel {
  static const viewType = 'agrolens/ar-view';
  static const _m = MethodChannel('agrolens/ar');
  static const _e = EventChannel('agrolens/ar/events');

  /// Event dari native: {type: frame|anchors|tracking|session|error, ...}.
  static Stream<Map<Object?, Object?>> events() => _e.receiveBroadcastStream().where((e) => e is Map).cast<Map<Object?, Object?>>();

  /// installed | needs_install | checking | unsupported | unknown
  static Future<String> availability() async {
    try {
      return await _m.invokeMethod<String>('availability') ?? 'unknown';
    } on MissingPluginException {
      return 'unsupported';
    } on PlatformException {
      return 'unknown';
    }
  }

  /// true bila tampilan Scan AR Unity (android/unityLibrary) ikut di dalam APK.
  static Future<bool> hasUnity() async {
    try {
      return await _m.invokeMethod<bool>('hasUnity') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Kondisi HP untuk Scan AR: suhu (thermal status Android 0..6, -1 = tidak diketahui) dan memori.
  static Future<({int thermal, bool lowMemory})> deviceState() async {
    try {
      final m = await _m.invokeMapMethod<String, dynamic>('deviceState');
      return (thermal: (m?['thermal'] as num?)?.toInt() ?? -1, lowMemory: m?['lowMemory'] == true);
    } on MissingPluginException {
      return (thermal: -1, lowMemory: false);
    } on PlatformException {
      return (thermal: -1, lowMemory: false);
    }
  }

  static Future<bool> requestInstall() async {
    try {
      return await _m.invokeMethod<bool>('requestInstall') ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> cameraPermission() async => await _m.invokeMethod<bool>('cameraPermission') ?? false;

  /// Memberi tahu native bahwa frame terakhir selesai dianalisis (frame berikutnya boleh dikirim).
  static Future<void> ackFrame() => _m.invokeMethod<void>('ackFrame');

  /// Pasang Anchor di titik (u, v) gambar tegak (0..1, koordinat yang sama dengan kotak deteksi).
  static Future<ArPlaceResult> place(String id, double u, double v) async {
    final r = await _m.invokeMethod<Map<Object?, Object?>>('place', {'id': id, 'u': u, 'v': v});
    if (r == null) return const ArPlaceResult(ok: false, reason: 'null');
    return ArPlaceResult(
      ok: r['ok'] == true,
      method: r['method'] as String?,
      distance: (r['distance'] as num?)?.toDouble(),
      reason: r['reason'] as String?,
      merged: r['merged'] as String?,
    );
  }

  static Future<void> remove(String id) => _m.invokeMethod<void>('remove', {'id': id});

  static Future<void> clear() => _m.invokeMethod<void>('clear');

  /// Lepas kamera ARCore (pause + close) sebelum halaman lain membuka kamera.
  static Future<void> release() async {
    try {
      await _m.invokeMethod<bool>('release');
    } on PlatformException {
      // tampilan AR sudah tidak ada: kamera sudah dilepas
    } on MissingPluginException {
      // bukan Android
    }
  }

  /// Petakan kotak (u1, v1, u2, v2 pada gambar tegak) ke piksel tampilan native.
  /// Gambar CPU ARCore dan gambar di layar bisa berbeda rasio, jadi pemetaan dilakukan oleh ARCore.
  static Future<List<Rect?>> mapBoxes(List<List<double>> boxes) async {
    if (boxes.isEmpty) return const [];
    final r = await _m.invokeMethod<List<Object?>>('mapBoxes', {'boxes': boxes}) ?? const [];
    return [
      for (final b in r)
        if (b is List && b.length == 4)
          Rect.fromLTRB((b[0] as num).toDouble(), (b[1] as num).toDouble(), (b[2] as num).toDouble(), (b[3] as num).toDouble())
        else
          null,
    ];
  }
}
