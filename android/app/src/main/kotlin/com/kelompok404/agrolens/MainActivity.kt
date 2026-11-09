package com.kelompok404.agrolens

import com.kelompok404.agrolens.ar.ArBridge
import com.kelompok404.agrolens.ar.ArViewFactory
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var ar: ArBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
