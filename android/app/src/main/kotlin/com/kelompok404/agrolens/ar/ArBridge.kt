package com.kelompok404.agrolens.ar

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.google.ar.core.ArCoreApk
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Jembatan Flutter <-> Android untuk Scan AR Unity (lib/features/ar/ar_channel.dart).
 * MethodChannel "agrolens/ar": cek tampilan Unity di APK, dukungan ARCore, pasang Google Play Services
 * for AR, izin kamera, dan kondisi HP (suhu, memori) untuk mode hemat.
 * Kamera AR, pelacakan, dan label 3D seluruhnya dijalankan Unity (unity/Agrolens_AR_PTC).
 */
class ArBridge(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private var pendingPermission: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "agrolens/ar").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "availability" -> result.success(availability())
            // Tampilan Scan AR Unity ikut APK bila android/unityLibrary ada saat build.
            "hasUnity" -> result.success(
                try {
                    Class.forName("com.unity3d.player.UnityPlayer")
                    true
                } catch (e: Throwable) {
                    false
                }
            )
            // Kondisi HP untuk Scan AR: suhu (PowerManager thermal status 0..6, -1 = tidak diketahui), memori yang
            // hampir habis, dan HP ber-RAM kecil (< 3 GB). Dipakai untuk mode hemat agar HP tidak macet.
            "deviceState" -> {
                val am = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
                val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    (activity.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager).currentThermalStatus
                } else -1
                result.success(
                    mapOf(
                        "thermal" to thermal,
                        "lowMemory" to mi.lowMemory,
                        "lowRam" to (am.isLowRamDevice || mi.totalMem < 3L * 1024 * 1024 * 1024),
                        "availMb" to (mi.availMem / (1024 * 1024)).toInt(),
                    )
                )
            }
            // Folder file aplikasi di penyimpanan bersama (Android/data/<paket>/files), untuk log uji Scan AR
            // (AGRO_SCAN_LOG). Dapat dibaca lewat adb tanpa root.
            "debugDir" -> result.success(activity.getExternalFilesDir(null)?.absolutePath)
            "requestInstall" -> try {
                val s = ArCoreApk.getInstance().requestInstall(activity, true)
                result.success(s == ArCoreApk.InstallStatus.INSTALLED)
            } catch (e: Exception) {
                result.error("install", e.message, null)
            }
            // Cek izin kamera tanpa memunculkan dialog (dipakai saat kembali dari Pengaturan).
            "cameraGranted" -> result.success(
                activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
            )
            // Halaman info aplikasi di Pengaturan Android. Izin kamera yang ditolak permanen ("Jangan tanya lagi")
            // tidak bisa diminta ulang lewat dialog, hanya bisa diubah di sana.
            "openAppSettings" -> try {
                activity.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
                )
                result.success(true)
            } catch (e: Exception) {
                result.success(false)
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
            else -> result.notImplemented()
        }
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
        private const val PERMISSION_REQUEST = 4041
    }
}
