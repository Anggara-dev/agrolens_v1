package com.kelompok404.agrolens.ar

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.ar.core.ArCoreApk
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Jembatan Flutter <-> ARCore.
 * - MethodChannel "agrolens/ar": cek dukungan ARCore, pasang Google Play Services for AR, izin kamera,
 *   pasang/hapus Anchor, petakan kotak deteksi ke layar.
 * - EventChannel "agrolens/ar/events": frame kamera untuk model, posisi Anchor di layar, status tracking, error.
 */
class ArBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var pendingPermission: MethodChannel.Result? = null

    var view: ArScanView? = null
        private set

    init {
        MethodChannel(messenger, "agrolens/ar").setMethodCallHandler(this)
        EventChannel(messenger, "agrolens/ar/events").setStreamHandler(this)
    }

    fun attach(v: ArScanView) {
        view = v
    }

    fun detach(v: ArScanView) {
        if (view === v) view = null
    }

    fun emit(event: Map<String, Any?>) {
        main.post { sink?.success(event) }
    }

    fun emitError(code: String, message: String) {
        emit(mapOf("type" to "error", "code" to code, "message" to message))
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "availability" -> result.success(availability())
            // Tampilan Scan AR Unity ikut APK bila android/unityLibrary ada saat build. HP dengan RAM kecil
            // (< 3 GB atau ditandai low-RAM oleh Android) memakai Scan AR native yang jauh lebih ringan,
            // agar tidak macet/tertutup paksa karena memori habis.
            "hasUnity" -> result.success(
                try {
                    Class.forName("com.unity3d.player.UnityPlayer")
                    !lowMemoryDevice()
                } catch (e: Throwable) {
                    false
                }
            )
            // Kondisi HP untuk Scan AR: suhu (PowerManager thermal status 0..6, -1 = tidak diketahui)
            // dan memori yang hampir habis. Dipakai untuk mode hemat agar HP tidak macet.
            "deviceState" -> {
                val am = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
                val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    (activity.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager).currentThermalStatus
                } else -1
                result.success(mapOf("thermal" to thermal, "lowMemory" to mi.lowMemory, "availMb" to (mi.availMem / (1024 * 1024)).toInt()))
            }
            "requestInstall" -> try {
                val s = ArCoreApk.getInstance().requestInstall(activity, true)
                result.success(s == ArCoreApk.InstallStatus.INSTALLED)
            } catch (e: Exception) {
                result.error("install", e.message, null)
            }
            "cameraPermission" -> {
                if (activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else {
                    pendingPermission?.success(false)
                    pendingPermission = result
                    activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
                }
            }
            "ackFrame" -> {
                view?.ackFrame()
                result.success(null)
            }
            "place" -> {
                val v = view ?: return result.error("no_view", "Tampilan AR belum aktif", null)
                val id = call.argument<String>("id") ?: return result.error("args", "id kosong", null)
                val u = call.argument<Double>("u") ?: 0.5
                val y = call.argument<Double>("v") ?: 0.5
                v.place(id, u, y) { r -> main.post { result.success(r) } }
            }
            "remove" -> {
                call.argument<String>("id")?.let { view?.remove(it) }
                result.success(null)
            }
            "clear" -> {
                view?.clearAnchors()
                result.success(null)
            }
            "release" -> {
                view?.release()
                result.success(true)
            }
            "mapBoxes" -> {
                val v = view ?: return result.success(emptyList<Any>())
                @Suppress("UNCHECKED_CAST")
                val boxes = (call.argument<List<Any?>>("boxes") ?: emptyList())
                    .map { b -> (b as List<Any?>).map { (it as Number).toDouble() } }
                v.mapBoxes(boxes) { r -> main.post { result.success(r) } }
            }
            else -> result.notImplemented()
        }
    }

    private fun lowMemoryDevice(): Boolean {
        val am = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        return am.isLowRamDevice || mi.totalMem < 3L * 1024 * 1024 * 1024
    }

    private fun availability(): String {
        val a = ArCoreApk.getInstance().checkAvailability(activity)
        return when {
            a == ArCoreApk.Availability.SUPPORTED_INSTALLED -> "installed"
            a == ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD ||
                a == ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "needs_install"
            a.isTransient -> "checking"
            a == ArCoreApk.Availability.UNSUPPORTED_DEVICE_NOT_CAPABLE -> "unsupported"
            else -> "unknown"
        }
    }

    /** Dipanggil MainActivity. true bila permintaan izin ini milik AR. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermission?.success(granted)
        pendingPermission = null
        return true
    }

    companion object {
        const val VIEW_TYPE = "agrolens/ar-view"
        private const val PERMISSION_REQUEST = 4041
    }
}

class ArViewFactory(private val activity: Activity, private val bridge: ArBridge) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView = ArScanView(activity, bridge)
}
