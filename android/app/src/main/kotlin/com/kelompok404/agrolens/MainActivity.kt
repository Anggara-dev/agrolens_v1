package com.kelompok404.agrolens

import com.kelompok404.agrolens.ar.ArBridge
import com.kelompok404.agrolens.ar.ArViewFactory
import com.learntoflutter.flutter_embed_unity_android.unity.FakeUnityPlayerActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugins.GeneratedPluginRegistrant

// FakeUnityPlayerActivity (flutter_embed_unity) = FlutterActivity + field mUnityPlayer yang dicari Unity saat
// memakai XR/ARCore. Dibutuhkan tampilan Scan AR Unity (lib/features/ar/unity_scan_page.dart).
class MainActivity : FakeUnityPlayerActivity() {
    private var ar: ArBridge? = null

     override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        GeneratedPluginRegistrant.registerWith(flutterEngine)   // ← tambahkan baris ini
        // Scan AR (ARCore): tampilan kamera AR + channel ke Dart (lib/features/ar).
        val bridge = ArBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        ar = bridge
        flutterEngine.platformViewsController.registry
            .registerViewFactory(ArBridge.VIEW_TYPE, ArViewFactory(this, bridge))
    }

    override fun onResume() {
        super.onResume()
        ar?.view?.resume()
    }

    override fun onPause() {
        ar?.view?.pause()
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        ar?.onPermissionResult(requestCode, grantResults)
    }
}
