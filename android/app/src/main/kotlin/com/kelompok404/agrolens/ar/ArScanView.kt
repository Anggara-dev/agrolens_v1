package com.kelompok404.agrolens.ar

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.SystemClock
import android.view.Surface
import android.view.View
import com.google.ar.core.Anchor
import com.google.ar.core.Camera
import com.google.ar.core.Config
import com.google.ar.core.Coordinates2d
import com.google.ar.core.DepthPoint
import com.google.ar.core.Frame
import com.google.ar.core.HitResult
import com.google.ar.core.Plane
import com.google.ar.core.Point
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.NotYetAvailableException
import io.flutter.plugin.platform.PlatformView
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentLinkedQueue
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.atan2
import kotlin.math.sqrt

/**
 * Tampilan kamera ARCore untuk Scan AR (FR-33..FR-35).
 *
 * Alur:
 * 1. ARCore memegang kamera dan menggambar gambar kamera (BackgroundRenderer).
 * 2. Tiap ±[FRAME_INTERVAL_MS] gambar kamera CPU (YUV_420_888) dikirim ke Dart, lalu dianalisis
 *    oleh model yang sama dengan Scan biasa (YOLO + CNN + Plant Health Model).
 * 3. Dart meminta [place] di tengah kotak deteksi -> hit test ARCore -> Anchor (titik tetap di dunia nyata).
 * 4. Tiap frame posisi semua Anchor diproyeksikan ke layar dan dikirim ke Dart untuk menggambar label.
 *
 * AR hanya media visualisasi; diagnosis tetap dari Computer Vision (FR-36).
 * Semua akses Session/Frame/Anchor terjadi di thread GL; permintaan dari Dart diantrekan ke [ops].
 */
class ArScanView(private val activity: Activity, private val bridge: ArBridge) : PlatformView, GLSurfaceView.Renderer {
    private val surface = GLSurfaceView(activity)
    private val background = BackgroundRenderer()
    private var session: Session? = null
    private var resumed = false
    private var depthSupported = false

    private var viewW = 0
    private var viewH = 0
    private var rotation = 90 // putaran gambar CPU (searah jarum jam) agar tegak, sama seperti sensorOrientation

    // Pengiriman frame ke Dart: satu frame dalam proses (Dart memanggil ackFrame setelah selesai).
    @Volatile private var frameInFlight = false
    private var frameSentAt = 0L
    private var imageW = 0
    private var imageH = 0

    private val anchors = LinkedHashMap<String, Anchor>() // hanya diakses di thread GL
    // Arah hadap tiap label (vektor horizontal anchor -> kamera saat label dipasang). Label "diam" di dunia
    // nyata: bila pengguna memutari tanaman, kartu terlihat miring sesuai sudut pandang (efek 3D).
    private val facing = HashMap<String, FloatArray>()
    private val ops = ConcurrentLinkedQueue<(Frame) -> Unit>()
    private var anchorsSentAt = 0L
    private var lastTracking = ""

    init {
        surface.preserveEGLContextOnPause = true
        surface.setEGLContextClientVersion(2)
        surface.setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        surface.setRenderer(this)
        surface.renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
        surface.setWillNotDraw(false)
        bridge.attach(this)
        try {
            createSession()
            resume()
        } catch (e: Exception) {
            bridge.emitError("session", e.message ?: e.javaClass.simpleName)
        }
    }

    override fun getView(): View = surface

    override fun dispose() {
        bridge.detach(this)
        release()
    }

    /**
     * Lepas kamera ARCore sekarang juga (pause + close). Dipanggil Dart SEBELUM pindah ke Scan 2D:
     * bila plugin kamera Scan 2D membuka kamera saat ARCore masih memegangnya, kamera ARCore direbut dan
     * ARCore crash ("Session has been closed; further changes are illegal", logcat 10/11). Aman dipanggil berkali-kali.
     */
    fun release() {
        ops.clear()
        pause()
        try {
            session?.close()
        } catch (_: Exception) {
        }
        session = null
    }

    // ------------------------------------------------------------------ siklus hidup

    private fun createSession() {
        val s = Session(activity)
        val c = Config(s)
        c.focusMode = Config.FocusMode.AUTO
        // Deteksi bidang dimatikan: label ditempel lewat Depth / titik fitur / Instant Placement, dan pencarian
        // bidang memakan CPU yang dibutuhkan model AI (uji HP: YOLO 2–3 detik saat CPU direbut ARCore).
        c.planeFindingMode = Config.PlaneFindingMode.DISABLED
        // Daun padi bukan bidang datar: Instant Placement menaruh Anchor langsung dengan perkiraan jarak,
        // lalu ARCore memperbaiki posisinya. Depth API (bila HP mendukung) memberi titik 3D pada objek.
        c.instantPlacementMode = Config.InstantPlacementMode.LOCAL_Y_UP
        depthSupported = s.isDepthModeSupported(Config.DepthMode.AUTOMATIC)
        if (depthSupported) c.depthMode = Config.DepthMode.AUTOMATIC
        s.configure(c)
        session = s
        rotation = imageRotation(s)
        bridge.emit(mapOf("type" to "session", "depth" to depthSupported, "rotation" to rotation))
    }

    /** Putaran gambar kamera relatif terhadap layar (kamera belakang), sama dengan cara Scan 2D memakai sensorOrientation. */
    private fun imageRotation(s: Session): Int {
        val sensor = try {
            val cm = activity.getSystemService(CameraManager::class.java)
            cm.getCameraCharacteristics(s.cameraConfig.cameraId).get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        } catch (_: Exception) {
            90
        }
        val display = when (displayRotation()) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        return (sensor - display + 360) % 360
    }

    @Suppress("DEPRECATION")
    private fun displayRotation(): Int = activity.windowManager.defaultDisplay.rotation

    fun resume() {
        val s = session ?: return
        if (resumed) return
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            bridge.emitError("permission", "Izin kamera belum diberikan")
            return
        }
        try {
            s.resume()
            surface.onResume()
            resumed = true
        } catch (e: CameraNotAvailableException) {
            bridge.emitError("camera", "Kamera sedang dipakai aplikasi lain atau tidak tersedia")
        } catch (e: Exception) {
            bridge.emitError("session", e.message ?: e.javaClass.simpleName)
        }
    }

    fun pause() {
        if (!resumed) return
        resumed = false
        surface.onPause()
        try {
            session?.pause()
        } catch (_: Exception) {
        }
    }

    // ------------------------------------------------------------------ permintaan dari Dart

    fun ackFrame() {
        frameInFlight = false
    }

    /**
     * Pasang Anchor di titik (u, v) gambar tegak (0..1, sama dengan koordinat kotak deteksi).
     * [done] menerima hasil: ok, cara (depth/plane/point/instant), jarak (m), atau alasan gagal.
     */
    fun place(id: String, u: Double, v: Double, done: (Map<String, Any?>) -> Unit) {
        ops.add { frame ->
            val cam = frame.camera
            if (cam.trackingState != TrackingState.TRACKING) {
                done(mapOf("ok" to false, "reason" to "tracking"))
                return@add
            }
            val p = toView(frame, u, v)
            if (p == null) {
                done(mapOf("ok" to false, "reason" to "no_image"))
                return@add
            }
            var hit: HitResult? = null
            var method = ""
            for (h in frame.hitTest(p[0], p[1])) {
                val t = h.trackable
                method = when {
                    t is DepthPoint -> "depth"
                    t is Plane && t.isPoseInPolygon(h.hitPose) -> "plane"
                    t is Point -> "point"
                    else -> ""
                }
                if (method.isNotEmpty()) {
                    hit = h
                    break
                }
            }
            if (hit == null) {
                val r = frame.hitTestInstantPlacement(p[0], p[1], INSTANT_DISTANCE_M)
                if (r.isNotEmpty()) {
                    hit = r[0]
                    method = "instant"
                }
            }
            if (hit == null) {
                done(mapOf("ok" to false, "reason" to "no_hit"))
                return@add
            }
            // Sudah ada label di titik 3D yang sama (tanaman yang sama)? Pakai label itu, jangan menumpuk.
            // Batas mengikuti jarak: makin jauh dari HP, makin longgar (25% jarak kamera, minimal 5 cm).
            val hp = hit.hitPose.translation
            val camDist = distance(cam.pose.translation, hp)
            val limit = maxOf(MERGE_MIN_M, MERGE_RATIO * camDist)
            val same = anchors.entries
                .filter { it.value.trackingState != TrackingState.STOPPED }
                .minByOrNull { distance(it.value.pose.translation, hp) }
            if (same != null && distance(same.value.pose.translation, hp) < limit) {
                done(mapOf("ok" to true, "merged" to same.key, "method" to method, "distance" to camDist.toDouble()))
                return@add
            }
            val anchor = hit.createAnchor()
            anchors.remove(id)?.detach()
            anchors[id] = anchor
            facing[id] = horizontalDir(anchor.pose.translation, cam.pose.translation)
            while (anchors.size > MAX_ANCHORS) {
                val oldest = anchors.keys.first()
                anchors.remove(oldest)?.detach()
                facing.remove(oldest)
            }
            done(mapOf("ok" to true, "method" to method, "distance" to distance(cam, anchor).toDouble()))
        }
    }

    fun remove(id: String) {
        ops.add {
            anchors.remove(id)?.detach()
            facing.remove(id)
        }
    }

    fun clearAnchors() {
        ops.add {
            for (a in anchors.values) a.detach()
            anchors.clear()
            facing.clear()
        }
    }

    /** Petakan kotak (u1, v1, u2, v2 pada gambar tegak) ke piksel tampilan. Hasil [x1, y1, x2, y2] per kotak. */
    fun mapBoxes(boxes: List<List<Double>>, done: (List<List<Double>>) -> Unit) {
        ops.add { frame ->
            val out = ArrayList<List<Double>>(boxes.size)
            for (b in boxes) {
                val a = toView(frame, b[0], b[1])
                val c = toView(frame, b[2], b[3])
                if (a == null || c == null) {
                    out.add(emptyList())
                    continue
                }
                out.add(listOf(
                    minOf(a[0], c[0]).toDouble(), minOf(a[1], c[1]).toDouble(),
                    maxOf(a[0], c[0]).toDouble(), maxOf(a[1], c[1]).toDouble(),
                ))
            }
            done(out)
        }
    }

    // ------------------------------------------------------------------ GLSurfaceView.Renderer

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        try {
            background.createOnGlThread()
            session?.setCameraTextureName(background.textureId)
        } catch (e: Exception) {
            bridge.emitError("render", e.message ?: e.javaClass.simpleName)
        }
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewW = width
        viewH = height
        session?.setDisplayGeometry(displayRotation(), width, height)
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return
        if (!resumed) return
        val frame = try {
            s.update()
        } catch (e: Exception) {
            return
        }
        background.draw(frame)
        val cam = frame.camera
        while (true) {
            val op = ops.poll() ?: break
            try {
                op(frame)
            } catch (e: Exception) {
                bridge.emitError("op", e.message ?: e.javaClass.simpleName)
            }
        }
        emitTracking(cam)
        sendFrame(frame)
        emitAnchors(cam)
    }

    // ------------------------------------------------------------------ pembantu (thread GL)

    /** (u, v) gambar tegak -> piksel gambar CPU (kebalikan rotasi di frame_preprocess.dart) -> piksel tampilan. */
    private fun toView(frame: Frame, u: Double, v: Double): FloatArray? {
        if (imageW == 0 || imageH == 0) return null
        val w = imageW.toFloat()
        val h = imageH.toFloat()
        val uf = u.toFloat()
        val vf = v.toFloat()
        val img = when (rotation) {
            90 -> floatArrayOf(vf * w, (1 - uf) * h)
            180 -> floatArrayOf((1 - uf) * w, (1 - vf) * h)
            270 -> floatArrayOf((1 - vf) * w, uf * h)
            else -> floatArrayOf(uf * w, vf * h)
        }
        val out = FloatArray(2)
        frame.transformCoordinates2d(Coordinates2d.IMAGE_PIXELS, img, Coordinates2d.VIEW, out)
        return out
    }

    private fun sendFrame(frame: Frame) {
        val now = SystemClock.elapsedRealtime()
        if (frameInFlight && now - frameSentAt < FRAME_TIMEOUT_MS) return
        if (now - frameSentAt < FRAME_INTERVAL_MS) return
        val image = try {
            frame.acquireCameraImage()
        } catch (_: NotYetAvailableException) {
            return
        } catch (_: Exception) {
            return
        }
        try {
            val p = image.planes
            if (p.size < 3) return
            imageW = image.width
            imageH = image.height
            bridge.emit(mapOf(
                "type" to "frame",
                "w" to image.width,
                "h" to image.height,
                "y" to p[0].buffer.copyBytes(),
                "u" to p[1].buffer.copyBytes(),
                "v" to p[2].buffer.copyBytes(),
                "yRow" to p[0].rowStride,
                "uvRow" to p[1].rowStride,
                "uvPix" to p[1].pixelStride,
                "rot" to rotation,
            ))
            frameInFlight = true
            frameSentAt = now
        } finally {
            image.close()
        }
    }

    private fun emitTracking(cam: Camera) {
        val state = cam.trackingState.name + ":" + cam.trackingFailureReason.name
        if (state == lastTracking) return
        lastTracking = state
        bridge.emit(mapOf(
            "type" to "tracking",
            "state" to cam.trackingState.name,
            "reason" to cam.trackingFailureReason.name,
        ))
    }

    /** Proyeksikan posisi 3D tiap Anchor ke piksel tampilan (±30 kali/detik). */
    private fun emitAnchors(cam: Camera) {
        val now = SystemClock.elapsedRealtime()
        if (now - anchorsSentAt < ANCHOR_INTERVAL_MS) return
        anchorsSentAt = now
        if (viewW == 0 || viewH == 0) return
        val proj = FloatArray(16)
        val view = FloatArray(16)
        val vp = FloatArray(16)
        cam.getProjectionMatrix(proj, 0, 0.05f, 100f)
        cam.getViewMatrix(view, 0)
        Matrix.multiplyMM(vp, 0, proj, 0, view, 0)
        val camPos = cam.pose.translation
        val items = ArrayList<Map<String, Any?>>(anchors.size)
        val it = anchors.entries.iterator()
        while (it.hasNext()) {
            val (id, a) = it.next()
            if (a.trackingState == TrackingState.STOPPED) {
                it.remove()
                facing.remove(id)
                continue
            }
            val t = a.pose.translation
            // Sudut putar kartu (radian, sekitar sumbu tegak): arah hadap awal -> arah kamera sekarang.
            val f = facing[id]
            val now = horizontalDir(t, camPos)
            val yaw = if (f == null) 0f else atan2(f[2] * now[0] - f[0] * now[2], f[0] * now[0] + f[2] * now[2])
            val clip = FloatArray(4)
            Matrix.multiplyMV(clip, 0, vp, 0, floatArrayOf(t[0], t[1], t[2], 1f), 0)
            val inFront = clip[3] > 0f
            val nx = if (inFront) clip[0] / clip[3] else 0f
            val ny = if (inFront) clip[1] / clip[3] else 0f
            items.add(mapOf(
                "id" to id,
                "x" to ((nx + 1f) / 2f * viewW).toDouble(),
                "y" to ((1f - ny) / 2f * viewH).toDouble(),
                "on" to (inFront && nx in -1.1f..1.1f && ny in -1.1f..1.1f),
                "dist" to distance(cam, a).toDouble(),
                "state" to a.trackingState.name,
                "yaw" to yaw.toDouble(),
            ))
        }
        bridge.emit(mapOf("type" to "anchors", "w" to viewW, "h" to viewH, "items" to items))
    }

    private fun distance(cam: Camera, a: Anchor): Float = distance(cam.pose.translation, a.pose.translation)

    /** Vektor satuan horizontal (bidang x-z, sumbu y ke atas) dari [from] ke [to]. */
    private fun horizontalDir(from: FloatArray, to: FloatArray): FloatArray {
        val dx = to[0] - from[0]
        val dz = to[2] - from[2]
        val len = sqrt(dx * dx + dz * dz)
        return if (len < 1e-4f) floatArrayOf(0f, 0f, 1f) else floatArrayOf(dx / len, 0f, dz / len)
    }

    private fun distance(c: FloatArray, t: FloatArray): Float {
        val dx = c[0] - t[0]
        val dy = c[1] - t[1]
        val dz = c[2] - t[2]
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    private fun ByteBuffer.copyBytes(): ByteArray {
        val d = duplicate()
        d.rewind()
        val b = ByteArray(d.remaining())
        d.get(b)
        return b
    }

    private companion object {
        const val FRAME_INTERVAL_MS = 150L // jeda minimum antar frame; kecepatan nyata dibatasi lama inferensi (ackFrame)
        const val FRAME_TIMEOUT_MS = 3000L // bila Dart tidak membalas, kirim frame berikutnya
        const val ANCHOR_INTERVAL_MS = 33L
        const val INSTANT_DISTANCE_M = 0.6f // perkiraan jarak awal HP ke tanaman saat Scan
        const val MAX_ANCHORS = 6
        const val MERGE_MIN_M = 0.05f
        const val MERGE_RATIO = 0.25f
    }
}
