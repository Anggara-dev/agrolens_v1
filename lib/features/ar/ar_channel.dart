// Jembatan Dart <-> Android untuk Scan AR Unity (Kotlin: android/.../ar/ArBridge.kt).
// Kamera AR dan label 3D dijalankan Unity; channel ini hanya memeriksa kesiapan HP.
// AR hanya media visualisasi hasil analisis; diagnosis tetap dari Computer Vision (FR-36).
import 'dart:async';

import 'package:flutter/services.dart';

class ArChannel {
  static const _m = MethodChannel('agrolens/ar');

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

  /// true bila tampilan Scan AR Unity (android/unityLibrary) ikut di dalam APK dan dapat berjalan di HP ini.
  static Future<bool> hasUnity() async {
    try {
      return await _m.invokeMethod<bool>('hasUnity') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Kondisi HP untuk Scan AR: suhu (thermal status Android 0..6, -1 = tidak diketahui), memori yang hampir
  /// habis, dan HP ber-RAM kecil (< 3 GB, selalu memakai mode hemat).
  static Future<({int thermal, bool lowMemory, bool lowRam})> deviceState() async {
    try {
      final m = await _m.invokeMapMethod<String, dynamic>('deviceState');
      return (
        thermal: (m?['thermal'] as num?)?.toInt() ?? -1,
        lowMemory: m?['lowMemory'] == true,
        lowRam: m?['lowRam'] == true,
      );
    } on MissingPluginException {
      return (thermal: -1, lowMemory: false, lowRam: false);
    } on PlatformException {
      return (thermal: -1, lowMemory: false, lowRam: false);
    }
  }

  /// Folder file aplikasi yang dapat dibaca adb (`Android/data/<paket>/files`); null bila tidak tersedia.
  static Future<String?> debugDir() async {
    try {
      return await _m.invokeMethod<String>('debugDir');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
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

  /// true bila izin kamera sudah diberikan. Tidak memunculkan dialog izin.
  static Future<bool> cameraGranted() async {
    try {
      return await _m.invokeMethod<bool>('cameraGranted') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Membuka info aplikasi di Pengaturan Android, tempat izin yang ditolak permanen dapat diubah.
  static Future<void> openAppSettings() async {
    try {
      await _m.invokeMethod<bool>('openAppSettings');
    } on MissingPluginException {
      // bukan Android
    } on PlatformException {
      // Pengaturan tidak dapat dibuka; pengguna tetap bisa membukanya sendiri
    }
  }
}
