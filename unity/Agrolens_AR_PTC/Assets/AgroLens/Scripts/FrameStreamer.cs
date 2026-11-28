// Mengirim gambar kamera ARCore ke Flutter untuk dianalisis model AgroLens (YOLO + MobileNetV3 + PHM).
// Gambar CPU ARCore diperkecil (sisi terpanjang 416 px = ukuran input YOLO, lebih besar tidak menambah
// ketelitian), diputar tegak sesuai orientasi layar, lalu dikirim sebagai JPEG base64. Frame berikutnya baru
// dikirim setelah Flutter membalas frame_result (tidak menumpuk). Posisi kamera tiap frame dicatat agar
// label ditempel memakai posisi kamera saat gambar itu diambil, bukan saat hasilnya tiba.
using System;
using System.Collections.Generic;
using Unity.Collections;
using UnityEngine;
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;

namespace AgroLens.AR
{
    public class FrameStreamer : MonoBehaviour
    {
        public ARCameraManager cameraManager;
        [Tooltip("Jeda minimal antar-frame (detik)")] public float interval = 0.3f;
        [Tooltip("Jeda minimal antar-frame pada mode hemat (HP panas / memori menipis)")] public float ecoInterval = 0.75f;
        [Tooltip("Sisi terpanjang gambar yang dikirim (px)")] public int maxSide = 416;
        [Range(40, 95)] public int jpegQuality = 80;

        public bool Streaming { get; set; } = true;

        /// <summary>Mode hemat: frame dikirim lebih jarang.</summary>
        public bool Eco { get; set; }

        const int PoseHistory = 48;
        readonly Dictionary<int, Pose> _poses = new Dictionary<int, Pose>();
        readonly Queue<int> _poseOrder = new Queue<int>();

        /// <summary>Posisi kamera saat frame [seq] diambil.</summary>
        public bool TryGetPose(int seq, out Pose pose) => _poses.TryGetValue(seq, out pose);

        /// <summary>Rasio lebar/tinggi gambar tegak terakhir (untuk memetakan kotak deteksi ke layar).</summary>
        public float ImageAspect { get; private set; } = 3f / 4f;

        Texture2D _tex;
        byte[] _rotated;
        int _seq;
        float _lastSent = -10f;
        bool _awaiting;

        void OnEnable()
        {
            if (cameraManager != null) cameraManager.frameReceived += OnFrame;
            if (AgroBridge.Instance != null) AgroBridge.Instance.FrameResultReceived += OnResult;
        }

        void OnDisable()
        {
            if (cameraManager != null) cameraManager.frameReceived -= OnFrame;
            if (AgroBridge.Instance != null) AgroBridge.Instance.FrameResultReceived -= OnResult;
        }

        void OnDestroy()
        {
            if (_tex != null) Destroy(_tex);
        }

        void OnResult(FrameResultMsg r)
        {
            if (r.seq == _seq) _awaiting = false;
        }

        void OnFrame(ARCameraFrameEventArgs _)
        {
            var bridge = AgroBridge.Instance;
            if (!Streaming || bridge == null || !bridge.Embedded) return;
            var now = Time.unscaledTime;
            if (now - _lastSent < (Eco ? ecoInterval : interval)) return;
            if (_awaiting && now - _lastSent < 2f) return; // Flutter belum membalas; batas tunggu 2 detik
            if (!cameraManager.TryAcquireLatestCpuImage(out var image)) return;

            using (image)
            {
                var factor = Mathf.Max(1, Mathf.CeilToInt(Mathf.Max(image.width, image.height) / (float)maxSide));
                var w = image.width / factor;
                var h = image.height / factor;
                var conv = new XRCpuImage.ConversionParams
                {
                    inputRect = new RectInt(0, 0, image.width, image.height),
                    outputDimensions = new Vector2Int(w, h),
                    outputFormat = TextureFormat.RGBA32,
                    transformation = XRCpuImage.Transformation.MirrorY, // baris bawah dulu, sesuai tekstur Unity
                };
                var size = image.GetConvertedDataSize(conv);
                using var raw = new NativeArray<byte>(size, Allocator.Temp);
                image.Convert(conv, raw);

                var rot = RotationForScreen();
                var (ow, oh) = rot % 180 == 0 ? (w, h) : (h, w);
                if (_rotated == null || _rotated.Length != ow * oh * 4) _rotated = new byte[ow * oh * 4];
                Rotate(raw, w, h, rot, _rotated);

                if (_tex == null || _tex.width != ow || _tex.height != oh)
                {
                    if (_tex != null) Destroy(_tex);
                    _tex = new Texture2D(ow, oh, TextureFormat.RGBA32, false);
                }
                _tex.LoadRawTextureData(_rotated);
                _tex.Apply(false);
                ImageAspect = ow / (float)oh;

                var jpg = _tex.EncodeToJPG(jpegQuality);
                _seq++;
                var cam = cameraManager.transform;
                _poses[_seq] = new Pose(cam.position, cam.rotation);
                _poseOrder.Enqueue(_seq);
                while (_poseOrder.Count > PoseHistory) _poses.Remove(_poseOrder.Dequeue());
                _awaiting = true;
                _lastSent = now;
                bridge.Send(new FrameOutMsg
                {
                    seq = _seq,
                    w = ow,
                    h = oh,
                    t = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                    jpg = Convert.ToBase64String(jpg),
                });
            }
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
        public static void Rotate(NativeArray<byte> src, int w, int h, int rot, byte[] dst)
        {
            if (rot == 0)
            {
                src.CopyTo(dst);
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
