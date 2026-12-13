// Mengirim gambar kamera ARCore ke Flutter untuk dianalisis model AgroLens (YOLO + MobileNetV3 + PHM).
// Gambar CPU ARCore (umumnya 640 x 480) dikirim tanpa diperkecil bila sisi terpanjangnya <= 640 px, diputar
// tegak sesuai orientasi layar, lalu dikirim sebagai JPEG base64. Flutter memperkecilnya ke 416 px (YOLO) dan
// 224 px (CNN) dengan rata-rata kotak, sama seperti dataset; memperkecil dulu di sini ke 416 px akan membuat
// gambar 640 x 480 menjadi 320 x 240 (faktor bulat 2) lalu diperbesar lagi oleh Flutter, sehingga bercak
// kecil hilang. Frame berikutnya baru
// dikirim setelah Flutter membalas frame_result (tidak menumpuk). Posisi kamera tiap frame dicatat agar
// label ditempel memakai posisi kamera saat gambar itu diambil, bukan saat hasilnya tiba.
// Gambar dikirim utuh (rasio input model tidak berubah), disertai bagian yang tampak di layar. Bagian itu
// dihitung dari intrinsik gambar CPU dan proyeksi kamera AR (CameraImageMap), karena gambar CPU bisa lebih sempit
// daripada latar kamera di layar; tanpa intrinsik dipakai anggapan aspect fill (sisi kiri-kanan terpotong).
// Thread utama Unity hanya mengambil gambar CPU ARCore (konversi native, cepat). Memutar gambar, JPEG, base64,
// dan JSON dikerjakan di thread latar (ImageConversion.EncodeArrayToJPG dan JsonUtility aman dipakai di luar
// thread utama), lalu pesannya dikirim dari Update. Sebelumnya semua itu di thread utama dan membuat tampilan
// kamera tersendat setiap kali frame dikirim (±3 kali per detik).
// Bidang Y (terang) gambar CPU setiap frame yang dikirim juga disimpan (8 terakhir), dan selama ada label yang
// jaraknya belum pasti gambar terang tetap diambil ±5 kali per detik walau analisis dijeda. Keduanya dipakai untuk
// mengukur jarak label dari gerak HP (DepthFromMotion). Hanya disalin (tanpa konversi), ±0,3 MB per gambar.
using System;
using System.Collections.Generic;
using System.Threading;
using Unity.Collections;
using UnityEngine;
using UnityEngine.Experimental.Rendering;
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;

namespace AgroLens.AR
{
    public class FrameStreamer : MonoBehaviour
    {
        public ARCameraManager cameraManager;
        [Tooltip("Jeda minimal antar-frame (detik)")] public float interval = 0.3f;
        [Tooltip("Jeda minimal antar-frame pada mode hemat (HP panas / memori menipis)")] public float ecoInterval = 0.75f;
        [Tooltip("Sisi terpanjang gambar yang dikirim (px)")] public int maxSide = 640;
        [Range(40, 95)] public int jpegQuality = 80;

        public bool Streaming { get; set; } = true;

        /// <summary>Mode hemat: frame dikirim lebih jarang.</summary>
        public bool Eco { get; set; }

        [Tooltip("Jeda minimal antar-gambar pantauan untuk jarak label dari gerak HP (detik)")] public float grayInterval = 0.2f;

        /// <summary>
        /// Ada label yang jaraknya belum pasti: gambar terang (bidang Y gambar CPU) tetap diambil walau analisis
        /// dijeda, untuk jarak label dari gerak HP (DepthFromMotion).
        /// </summary>
        public bool GrayWanted { get; set; }

        /// <summary>Gambar terang terbaru (frame yang dikirim atau gambar pantauan); [GrayVersion] bertambah tiap gambar baru.</summary>
        public GrayFrame LatestGray { get; private set; }

        public int GrayVersion { get; private set; }

        /// <summary>Gambar terang frame [seq] yang dikirim ke Flutter (rujukan jarak dari gerak HP); null bila sudah terhapus.</summary>
        public GrayFrame GrayOf(int seq)
        {
            foreach (var g in _sentGray)
                if (g != null && g.seq > 0 && g.seq == seq) return g;
            return null;
        }

        // Gambar terang 8 frame terakhir yang dikirim (hasil tervalidasi menunjuk salah satunya lewat seq), dan dua
        // gambar pantauan bergantian. Penampungnya dipakai ulang agar tidak membebani pengumpul sampah memori.
        const int GrayMaxSide = 640;
        readonly GrayFrame[] _sentGray = new GrayFrame[8];
        readonly GrayFrame[] _watchGray = { new GrayFrame { seq = -1 }, new GrayFrame { seq = -1 } };
        int _sentGrayNext, _watchNext;
        float _lastGray = -10f;

        const int PoseHistory = 48;
        readonly Dictionary<int, Pose> _poses = new Dictionary<int, Pose>();
        readonly Queue<int> _poseOrder = new Queue<int>();

        /// <summary>Posisi kamera saat frame [seq] diambil.</summary>
        public bool TryGetPose(int seq, out Pose pose) => _poses.TryGetValue(seq, out pose);

        /// <summary>Rasio lebar/tinggi gambar tegak terakhir (untuk memetakan kotak deteksi ke layar).</summary>
        public float ImageAspect { get; private set; } = 3f / 4f;

        /// <summary>Ukuran gambar tegak terakhir yang dikirim (diagnostik).</summary>
        public Vector2Int LastSize { get; private set; }

        /// <summary>Kecepatan putar kamera (derajat/detik), dihaluskan antar-frame kamera.</summary>
        public float AngularSpeed { get; private set; }

        /// <summary>Kecepatan geser kamera (meter/detik), dihaluskan antar-frame kamera.</summary>
        public float LinearSpeed { get; private set; }

        /// <summary>
        /// Kecepatan gerak gambar (derajat/detik) = putar + geser dilihat dari tanaman sejauh [AssumedDepth].
        /// Dikirim ke Flutter sebagai <c>motion</c>; frame di atas 40°/s tidak dianalisis (buram karena gerak).
        /// Geser ikut dihitung karena HP yang digeser ke samping hampir tidak berputar (di HP tercatat paling tinggi ±26°/s).
        /// </summary>
        public float ImageMotion => AngularSpeed + Mathf.Rad2Deg * LinearSpeed / AssumedDepth;

        /// <summary>Jarak tanaman yang dianggap (m), sama dengan perkiraan jarak label tanpa data kedalaman.</summary>
        const float AssumedDepth = 0.5f;

        Quaternion _prevRot;
        Vector3 _prevPos;
        float _prevRotAt = -1f;

        byte[] _raw, _rotated; // dipakai thread latar; frame berikutnya baru diambil setelah thread latar selesai
        int _seq, _sentSeq;
        float _lastSent = -10f;
        bool _awaiting;

        // hasil thread latar: pesan frame siap kirim (JSON), dikirim dari Update di thread utama
        volatile bool _encoding;
        readonly object _outLock = new object();
        string _outJson;
        int _outSeq;

        class Job
        {
            public int w, h, rot, quality;
            public FrameOutMsg msg;
        }

        // pemetaan titik gambar CPU -> arah pandang kamera (CameraImageMap); hanya dipakai di thread utama
        Camera _cam;
        XRCameraIntrinsics _intr;
        bool _hasIntr;
        int _rot = 90;

        /// <summary>Intrinsik gambar CPU tersedia dan sesuai; titik gambar dipetakan lewat intrinsik, bukan aspect fill.</summary>
        public bool HasIntrinsics => _hasIntr;

        public XRCameraIntrinsics Intrinsics => _intr;

        /// <summary>Arah pandang kamera (ruang lokal kamera, z = 1) ke titik (u, v) gambar tegak. false = tanpa intrinsik.</summary>
        public bool TryImageDir(float u, float v, out Vector3 dir)
        {
            dir = _hasIntr ? CameraImageMap.ImageToDir(_intr, _rot, u, v) : default;
            return _hasIntr;
        }

        void UpdateMapping(int cpuW, int cpuH, int rot)
        {
            _rot = rot;
            if (cameraManager.TryGetIntrinsics(out var k) && CameraImageMap.Valid(k, cpuW, cpuH))
            {
                _intr = k;
                _hasIntr = true;
            }
            else if (_hasIntr && !CameraImageMap.Valid(_intr, cpuW, cpuH))
            {
                _hasIntr = false; // ukuran gambar CPU berubah: intrinsik lama tidak berlaku
            }
        }

        /// <summary>Bagian gambar tegak (0..1, v dari atas) yang tampak di layar.</summary>
        Rect VisibleRect()
        {
            if (_hasIntr && _cam != null) return CameraImageMap.VisibleImageRect(_cam.projectionMatrix, _intr, _rot);
            var (fx, fy) = VisibleFraction(ImageAspect, Screen.width / (float)Mathf.Max(1, Screen.height));
            return Rect.MinMaxRect((1f - fx) / 2f, (1f - fy) / 2f, (1f + fx) / 2f, (1f + fy) / 2f);
        }

        void OnEnable()
        {
            if (cameraManager != null && _cam == null) _cam = cameraManager.GetComponent<Camera>();
            if (_cam == null) _cam = Camera.main;
            if (cameraManager != null) cameraManager.frameReceived += OnFrame;
            ListenForResults();
        }

        void Start() => ListenForResults();

        void OnDisable()
        {
            if (cameraManager != null) cameraManager.frameReceived -= OnFrame;
            if (_resultBridge != null) _resultBridge.FrameResultReceived -= OnResult;
            _resultBridge = null;
        }

        // AgroBridge yang balasan frame_result-nya didengarkan. OnEnable objek ini bisa berjalan sebelum
        // AgroBridge.Awake (urutan antar-objek scene tidak dijamin), saat AgroBridge.Instance masih null. Uji di HP
        // 10 Des 2026: langganan tidak pernah terjadi, sehingga setiap frame menunggu batas 2 detik dan analisis
        // hanya ±0,5 frame/detik walau satu analisis ±0,4 detik. Karena itu langganan diulang di Start dan saat
        // frame diambil sampai berhasil.
        AgroBridge _resultBridge;

        void ListenForResults()
        {
            var b = AgroBridge.Instance;
            if (b == null || b == _resultBridge) return;
            if (_resultBridge != null) _resultBridge.FrameResultReceived -= OnResult;
            _resultBridge = b;
            b.FrameResultReceived += OnResult;
        }

        void OnResult(FrameResultMsg r)
        {
            if (r.seq == _sentSeq) _awaiting = false;
        }

        bool HasOutput
        {
            get
            {
                lock (_outLock) return _outJson != null;
            }
        }

        void OnFrame(ARCameraFrameEventArgs _)
        {
            TrackMotion();
            var now = Time.unscaledTime;
            var bridge = AgroBridge.Instance;
            var send = Streaming && bridge != null && bridge.Embedded;
            if (send)
            {
                ListenForResults();
                if (_encoding || HasOutput) send = false; // frame sebelumnya masih disiapkan / belum terkirim
                else if (now - _lastSent < (Eco ? ecoInterval : interval)) send = false;
                else if (_awaiting && now - _lastSent < 2f) send = false; // Flutter belum membalas; batas tunggu 2 detik
            }
            // gambar pantauan untuk jarak label dari gerak HP (juga saat analisis dijeda setelah hasil tervalidasi)
            var watch = GrayWanted && now - _lastGray >= grayInterval;
            if (!send && !watch) return;
            if (!cameraManager.TryAcquireLatestCpuImage(out var image)) return;

            Job job = null;
            using (image)
            {
                var cam = cameraManager.transform;
                var pose = new Pose(cam.position, cam.rotation);
                if (send)
                {
                    job = PrepareFrame(image, pose);
                    var g = _sentGray[_sentGrayNext] ??= new GrayFrame();
                    if (CaptureGray(image, g, pose, _seq, now)) _sentGrayNext = (_sentGrayNext + 1) % _sentGray.Length;
                    else g.seq = -1;
                }
                else
                {
                    UpdateMapping(image.width, image.height, RotationForScreen());
                    if (CaptureGray(image, _watchGray[_watchNext], pose, 0, now)) _watchNext ^= 1;
                }
            }
            if (job == null) return;
            _lastSent = now;
            _encoding = true;
            if (!ThreadPool.QueueUserWorkItem(Encode, job)) _encoding = false;
        }

        /// <summary>
        /// Bidang Y (terang) gambar CPU ARCore -> [g], apa adanya (tanpa diputar; diperkecil hanya bila sisi
        /// terpanjangnya di atas 640 px). false bila formatnya bukan YUV ARCore atau intrinsik kamera tidak tersedia.
        /// </summary>
        bool CaptureGray(XRCpuImage image, GrayFrame g, Pose pose, int seq, float now)
        {
            if (!_hasIntr || image.format != XRCpuImage.Format.AndroidYuv420_888 || image.planeCount < 1) return false;
            var f = Mathf.Max(1, Mathf.CeilToInt(Mathf.Max(image.width, image.height) / (float)GrayMaxSide));
            int w = image.width / f, h = image.height / f;
            if (g.px == null || g.px.Length != w * h) g.px = new byte[w * h];
            var plane = image.GetPlane(0);
            var data = plane.data;
            int rs = plane.rowStride, ps = plane.pixelStride;
            for (var y = 0; y < h; y++)
            {
                var src = y * f * rs;
                if (f == 1 && ps == 1)
                {
                    var n = Mathf.Min(w, data.Length - src);
                    if (n <= 0) return false;
                    NativeArray<byte>.Copy(data, src, g.px, y * w, n);
                    continue;
                }
                for (var x = 0; x < w; x++)
                {
                    var si = src + x * f * ps;
                    if (si >= data.Length) return false;
                    g.px[y * w + x] = data[si];
                }
            }
            g.w = w;
            g.h = h;
            g.pose = pose;
            g.k = _intr;
            g.rot = _rot;
            g.seq = seq;
            g.time = now;
            _lastGray = now;
            LatestGray = g;
            GrayVersion++;
            return true;
        }

        /// <summary>Gambar CPU -> RGBA (dikirim ke thread latar) dan data frame. Pose kamera frame ini dicatat per seq.</summary>
        Job PrepareFrame(XRCpuImage image, Pose pose)
        {
            var factor = Mathf.Max(1, Mathf.CeilToInt(Mathf.Max(image.width, image.height) / (float)maxSide));
            var w = image.width / factor;
            var h = image.height / factor;
            var conv = new XRCpuImage.ConversionParams
            {
                inputRect = new RectInt(0, 0, image.width, image.height),
                outputDimensions = new Vector2Int(w, h),
                outputFormat = TextureFormat.RGBA32,
                // MirrorX = urutan baris dibalik (baris bawah dulu, sesuai tekstur Unity yang diharapkan Rotate dan
                // EncodeArrayToJPG). Dulu dipakai MirrorY, padahal MirrorY membalik kiri-kanan tiap baris. Cermin
                // kiri-kanan + baris yang dianggap terbalik = putar 180°, sehingga di HP uji (10 Des 2026) gambar
                // ke model terbalik dan kotak/label AR tertempel di titik cerminnya terhadap tengah gambar.
                transformation = XRCpuImage.Transformation.MirrorX,
            };
            var size = image.GetConvertedDataSize(conv);
            if (_raw == null || _raw.Length != size) _raw = new byte[size];
            using (var raw = new NativeArray<byte>(size, Allocator.Temp))
            {
                image.Convert(conv, raw);
                raw.CopyTo(_raw);
            }

            var rot = RotationForScreen();
            var (ow, oh) = rot % 180 == 0 ? (w, h) : (h, w);
            ImageAspect = ow / (float)oh;
            LastSize = new Vector2Int(ow, oh);
            UpdateMapping(image.width, image.height, rot);
            var view = VisibleRect();
            _seq++;
            _poses[_seq] = pose;
            _poseOrder.Enqueue(_seq);
            while (_poseOrder.Count > PoseHistory) _poses.Remove(_poseOrder.Dequeue());
            return new Job
            {
                w = w,
                h = h,
                rot = rot,
                quality = jpegQuality,
                msg = new FrameOutMsg
                {
                    seq = _seq,
                    w = ow,
                    h = oh,
                    t = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                    vx1 = view.xMin,
                    vy1 = view.yMin,
                    vx2 = view.xMax,
                    vy2 = view.yMax,
                    motion = ImageMotion,
                },
            };
        }

        /// <summary>Thread latar: putar gambar, JPEG, base64, JSON. Tidak menyentuh objek Unity.</summary>
        void Encode(object state)
        {
            var job = (Job)state;
            string json = null;
            try
            {
                json = EncodeFrame(_raw, job.w, job.h, job.rot, job.quality, job.msg, ref _rotated);
            }
            catch (Exception e)
            {
                Debug.LogWarning("[FrameStreamer] frame gagal disiapkan: " + e.Message);
            }
            lock (_outLock)
            {
                _outJson = json;
                _outSeq = job.msg.seq;
            }
            _encoding = false;
        }

        /// <summary>
        /// RGBA baris bawah dulu [raw] (w x h) -> diputar [rot]° -> JPEG -> pesan frame JSON. Aman dipanggil di
        /// thread mana pun; [rotated] adalah penampung yang dipakai ulang.
        /// </summary>
        public static string EncodeFrame(byte[] raw, int w, int h, int rot, int quality, FrameOutMsg msg, ref byte[] rotated)
        {
            var (ow, oh) = rot % 180 == 0 ? (w, h) : (h, w);
            if (rotated == null || rotated.Length != ow * oh * 4) rotated = new byte[ow * oh * 4];
            Rotate(raw, w, h, rot, rotated);
            var jpg = ImageConversion.EncodeArrayToJPG(rotated, GraphicsFormat.R8G8B8A8_UNorm, (uint)ow, (uint)oh, 0, quality);
            msg.jpg = Convert.ToBase64String(jpg);
            return JsonUtility.ToJson(msg);
        }

        void Update()
        {
            string json;
            int seq;
            lock (_outLock)
            {
                json = _outJson;
                seq = _outSeq;
                _outJson = null;
            }
            if (json == null) return;
            var bridge = AgroBridge.Instance;
            // dijeda (hasil tervalidasi, tombol jeda, lembar detail, halaman lain) selagi frame disiapkan: dibuang
            if (!Streaming || bridge == null || !bridge.Embedded) return;
            _sentSeq = seq;
            _awaiting = true;
            bridge.SendJson(json);
        }

        /// <summary>Kecepatan putar dan geser kamera dari pose antar-frame kamera (dihaluskan setengah-setengah).</summary>
        void TrackMotion()
        {
            var t = cameraManager.transform;
            var rot = t.rotation;
            var pos = t.position;
            var now = Time.unscaledTime;
            var dt = now - _prevRotAt;
            if (_prevRotAt >= 0 && dt > 0.001f && dt < 0.5f)
            {
                AngularSpeed = Mathf.Lerp(AngularSpeed, Quaternion.Angle(_prevRot, rot) / dt, 0.5f);
                LinearSpeed = Mathf.Lerp(LinearSpeed, Vector3.Distance(_prevPos, pos) / dt, 0.5f);
            }
            else if (_prevRotAt >= 0)
            {
                AngularSpeed = LinearSpeed = 0f; // jeda panjang (aplikasi dijeda): mulai lagi dari diam
            }
            _prevRot = rot;
            _prevPos = pos;
            _prevRotAt = now;
        }

        /// <summary>
        /// Porsi lebar dan tinggi gambar tegak yang tampak di layar. Latar kamera AR mengisi layar dan memotong
        /// bagian yang berlebih di tengah (sama dengan pemetaan ScanController.ImageToScreen).
        /// </summary>
        public static (float x, float y) VisibleFraction(float imageAspect, float screenAspect)
        {
            if (imageAspect <= 0 || screenAspect <= 0) return (1f, 1f);
            return imageAspect > screenAspect ? (screenAspect / imageAspect, 1f) : (1f, imageAspect / screenAspect);
        }

        /// <summary>Putaran searah jarum jam agar gambar kamera belakang tegak sesuai orientasi layar.</summary>
        static int RotationForScreen() => Screen.orientation switch
        {
            ScreenOrientation.Portrait => 90,
            ScreenOrientation.PortraitUpsideDown => 270,
            ScreenOrientation.LandscapeRight => 180,
            _ => 0,
        };

        /// <summary>
        /// Memutar gambar RGBA (baris bawah dulu, seperti tekstur Unity) sebesar 0/90/180/270° searah jarum jam.
        /// Rumus diturunkan dalam koordinat tampilan (y dari atas): titik (x, yt) berpindah ke
        /// 90°: (H-1-yt, x) · 180°: (W-1-x, H-1-yt) · 270°: (yt, W-1-x).
        /// </summary>
        public static void Rotate(byte[] src, int w, int h, int rot, byte[] dst)
        {
            if (rot == 0)
            {
                Buffer.BlockCopy(src, 0, dst, 0, w * h * 4);
                return;
            }
            int dw = rot == 180 ? w : h, dh = rot == 180 ? h : w;
            for (var ynt = 0; ynt < dh; ynt++)
            {
                var dstRow = (dh - 1 - ynt) * dw;
                for (var xn = 0; xn < dw; xn++)
                {
                    int s = rot switch
                    {
                        90 => xn * w + ynt, // baris sumber = H-1-yt dengan yt = H-1-xn
                        180 => ynt * w + (w - 1 - xn),
                        _ => (h - 1 - xn) * w + (w - 1 - ynt), // 270
                    };
                    int si = s * 4, di = (dstRow + xn) * 4;
                    dst[di] = src[si];
                    dst[di + 1] = src[si + 1];
                    dst[di + 2] = src[si + 2];
                    dst[di + 3] = 255;
                }
            }
        }
    }
}
