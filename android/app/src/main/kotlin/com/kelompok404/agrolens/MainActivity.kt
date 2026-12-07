package com.kelompok404.agrolens

import com.kelompok404.agrolens.ar.ArBridge
import com.learntoflutter.flutter_embed_unity_android.unity.FakeUnityPlayerActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugins.GeneratedPluginRegistrant

// FakeUnityPlayerActivity (flutter_embed_unity) = FlutterActivity + field mUnityPlayer yang dicari Unity saat
// memakai XR/ARCore. Dibutuhkan tampilan Scan AR Unity (lib/features/ar/unity_scan_page.dart).
class MainActivity : FakeUnityPlayerActivity() {
    private var ar: ArBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        GeneratedPluginRegistrant.registerWith(flutterEngine)
        // Scan AR: cek ARCore, izin kamera, dan kondisi HP (lib/features/ar/ar_channel.dart).
        ar = ArBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        ar?.onPermissionResult(requestCode, grantResults)
    }
}
