// Pemetaan titik pada gambar CPU ARCore (gambar yang dianalisis model) <-> arah pandang kamera <-> layar.
//
// Gambar CPU (umumnya 640 x 480) TIDAK selalu mencakup bidang pandang yang sama dengan gambar kamera di layar
// (tekstur GPU, mis. 1920 x 1080). Banyak HP menjalankan sensor dalam mode 16:9 lalu memotong sisi gambar 4:3,
// sehingga gambar CPU lebih sempit. Dulu kotak deteksi dipetakan dengan anggapan gambar CPU memenuhi layar seperti
// latar kamera. Di HP uji (Infinix X6833B, 3 Des 2026) akibatnya kotak dan label tampil ±1,3–1,6 kali lebih jauh dari
// tengah layar daripada bercaknya, misalnya di pojok foto, bukan di bercak. Uji ulang YOLO di laptop pada
// screenshot: tanpa pergeseran itu, kotak Blast jatuh tepat di bercak.
//
// Sekarang titik gambar dipetakan lewat intrinsik gambar CPU (ARCameraManager.TryGetIntrinsics: fokus dan titik
// pusat dalam piksel gambar CPU) menjadi arah pandang kamera. Arah itu diproyeksikan dengan matriks proyeksi kamera
// AR, matriks yang sama dengan yang dipakai latar kamera dan objek AR. Bila intrinsik tidak tersedia atau tidak
// sesuai dengan gambar CPU, pemetaan lama (aspect fill) dipakai.
//
// Koordinat gambar (u, v) = 0..1 pada gambar TEGAK yang dikirim ke Flutter (v dari atas). Arah pandang = ruang
// lokal kamera Unity (x kanan, y atas, z depan), dinormalkan ke z = 1.
using UnityEngine;
using UnityEngine.XR.ARSubsystems;

namespace AgroLens.AR
{
    public static class CameraImageMap
    {
        /// <summary>
        /// Intrinsik layak dipakai untuk gambar CPU [cpuW] x [cpuH] (belum diputar). Rasionya harus sama, agar
        /// intrinsik itu benar milik gambar CPU dan bukan milik tekstur GPU yang rasionya berbeda.
        /// </summary>
        public static bool Valid(XRCameraIntrinsics k, int cpuW, int cpuH)
        {
            var r = k.resolution;
            if (r.x <= 0 || r.y <= 0 || cpuW <= 0 || cpuH <= 0) return false;
            if (!(k.focalLength.x > 1f) || !(k.focalLength.y > 1f)) return false;
            return Mathf.Abs(r.x / (float)r.y - cpuW / (float)cpuH) < 0.02f;
        }

        /// <summary>Titik gambar tegak (u, v) -> arah pandang kamera. [rot] = putaran gambar CPU menjadi tegak (searah jarum jam).</summary>
        public static Vector3 ImageToDir(XRCameraIntrinsics k, int rot, float u, float v)
        {
            // gambar tegak -> gambar CPU (belum diputar), 0..1, y dari atas (kebalikan FrameStreamer.Rotate)
            float sx, sy;
            switch (rot)
            {
                case 90: sx = v; sy = 1f - u; break;
                case 270: sx = 1f - v; sy = u; break;
                case 180: sx = 1f - u; sy = 1f - v; break;
                default: sx = u; sy = v; break;
            }
            return RawToDir(k, rot, sx, sy);
        }

        /// <summary>Kebalikan [ImageToDir]. false bila arah tidak ke depan kamera.</summary>
        public static bool DirToImage(XRCameraIntrinsics k, int rot, Vector3 dir, out Vector2 uv)
        {
            uv = default;
            if (!DirToRaw(k, rot, dir, out var s)) return false;
            float sx = s.x, sy = s.y;
            switch (rot)
            {
                case 90: uv = new Vector2(1f - sy, sx); break;
                case 270: uv = new Vector2(sy, 1f - sx); break;
                case 180: uv = new Vector2(1f - sx, 1f - sy); break;
                default: uv = new Vector2(sx, sy); break;
            }
            return true;
        }

        /// <summary>
        /// Titik gambar CPU yang belum diputar (0..1, y dari atas, seperti data bidang Y ARCore) -> arah pandang
        /// kamera (z = 1). Dipakai juga oleh kedalaman dari gerak HP (DepthFromMotion), yang membaca gambar CPU apa adanya.
        /// </summary>
        public static Vector3 RawToDir(XRCameraIntrinsics k, int rot, float sx, float sy)
        {
            var a = (sx * k.resolution.x - k.principalPoint.x) / k.focalLength.x; // ke kanan gambar CPU
            var b = (sy * k.resolution.y - k.principalPoint.y) / k.focalLength.y; // ke bawah gambar CPU
            float right, down; // pada gambar tegak = pada layar
            switch (rot)
            {
                case 90: right = -b; down = a; break;
                case 270: right = b; down = -a; break;
                case 180: right = -a; down = -b; break;
                default: right = a; down = b; break;
            }
            return new Vector3(right, -down, 1f);
        }

        /// <summary>Kebalikan [RawToDir]. false bila arah tidak ke depan kamera.</summary>
        public static bool DirToRaw(XRCameraIntrinsics k, int rot, Vector3 dir, out Vector2 s)
        {
            s = default;
            if (dir.z <= 1e-5f) return false;
            var right = dir.x / dir.z;
            var down = -dir.y / dir.z;
            float a, b;
            switch (rot)
            {
                case 90: a = down; b = -right; break;
                case 270: a = -down; b = right; break;
                case 180: a = -right; b = -down; break;
                default: a = right; b = down; break;
            }
            s = new Vector2((a * k.focalLength.x + k.principalPoint.x) / k.resolution.x,
                (b * k.focalLength.y + k.principalPoint.y) / k.resolution.y);
            return true;
        }

        /// <summary>Arah pandang -> titik viewport (0..1, y dari bawah) dengan matriks proyeksi kamera AR.</summary>
        public static Vector2 DirToViewport(Matrix4x4 proj, Vector3 dir)
        {
            var ndc = proj.MultiplyPoint(new Vector3(dir.x, dir.y, -dir.z));
            return new Vector2((ndc.x + 1f) * 0.5f, (ndc.y + 1f) * 0.5f);
        }

        /// <summary>Titik viewport (0..1, y dari bawah) -> arah pandang kamera (z = 1).</summary>
        public static Vector3 ViewportToDir(Matrix4x4 proj, float x, float y)
        {
            var p = proj.inverse.MultiplyPoint(new Vector3(x * 2f - 1f, y * 2f - 1f, -1f)); // titik di bidang dekat
            var z = -p.z;
            return Mathf.Abs(z) < 1e-6f ? Vector3.forward : new Vector3(p.x / z, p.y / z, 1f);
        }

        /// <summary>
        /// Bagian gambar tegak (0..1, v dari atas) yang tampak di layar: keempat sudut layar dipetakan ke gambar.
        /// Bagian yang melewati tepi gambar dipotong ke 0..1.
        /// </summary>
        public static Rect VisibleImageRect(Matrix4x4 proj, XRCameraIntrinsics k, int rot)
        {
            float x1 = 1, y1 = 1, x2 = 0, y2 = 0;
            for (var i = 0; i < 4; i++)
            {
                if (!DirToImage(k, rot, ViewportToDir(proj, i & 1, i >> 1), out var uv)) return new Rect(0, 0, 1, 1);
                x1 = Mathf.Min(x1, uv.x);
                x2 = Mathf.Max(x2, uv.x);
                y1 = Mathf.Min(y1, uv.y);
                y2 = Mathf.Max(y2, uv.y);
            }
            x1 = Mathf.Clamp01(x1);
            y1 = Mathf.Clamp01(y1);
            x2 = Mathf.Clamp01(x2);
            y2 = Mathf.Clamp01(y2);
            return x2 - x1 < 0.05f || y2 - y1 < 0.05f ? new Rect(0, 0, 1, 1) : Rect.MinMaxRect(x1, y1, x2, y2);
        }
    }
}
