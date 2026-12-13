// Jarak label dari gerak HP (paralaks dua gambar kamera), untuk HP yang titik fitur ARCore-nya sedikit.
//
// Masalah (uji di Infinix X6833B, Des 2026): hampir semua titik fitur ARCore berisi NaN dan bidang jarang
// terdeteksi, sehingga banyak label ditempel dengan perkiraan jarak. Jarak yang salah tidak tampak selama HP diam,
// tetapi begitu HP digeser label ikut bergeser terhadap tanaman (paralaks). Akibatnya label kadang tetap di tempat
// (jaraknya dari titik fitur, benar) dan kadang ikut bergerak (jaraknya hanya perkiraan).
//
// Cara kerja: tanaman pasti berada pada garis pandang dari kamera saat frame yang dianalisis diambil (frame
// rujukan). Bagian kecil gambar di sekitar titik tanaman pada frame rujukan dicari lagi pada gambar kamera setelah HP
// bergeser. Setiap kemungkinan jarak di garis pandang itu diproyeksikan ke gambar baru (garis epipolar), dan jarak
// yang bagian gambarnya paling mirip adalah jarak tanaman. Kemiripan diukur dengan korelasi silang ternormalisasi
// (tidak terpengaruh perubahan terang/kontras). Bentuk bagian gambar ikut diubah sesuai perpindahan kamera (bidang
// yang menghadap kamera rujukan), sehingga putaran HP dan perubahan jarak yang kecil tetap cocok. Hasil hanya dipakai
// bila cocok kuat, unik (tidak ada tempat lain di garis itu yang hampir sama miripnya), dan paralaksnya cukup besar.
//
// Gambar yang dipakai adalah bidang Y (terang) gambar CPU ARCore apa adanya, tanpa diputar, dan dipetakan ke arah
// pandang kamera lewat intrinsik kamera (CameraImageMap.RawToDir / DirToRaw).
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.XR.ARSubsystems;

namespace AgroLens.AR
{
    /// <summary>Gambar terang (bidang Y gambar CPU ARCore, belum diputar) beserta pose kamera dan intrinsiknya.</summary>
    public sealed class GrayFrame
    {
        public int seq; // nomor frame yang dikirim ke Flutter; 0 = gambar pantauan, -1 = kosong
        public int w, h;
        public byte[] px;
        public Pose pose;
        public XRCameraIntrinsics k;
        public int rot;
        public float time;
    }

    /// <summary>Bagian gambar rujukan di titik tanaman, dan garis pandang kamera rujukan ke titik itu.</summary>
    public sealed class MotionRef
    {
        public Pose cam;
        public Vector3 dir; // garis pandang ke tanaman (dunia, panjang 1)
        public Vector3 d0, dx, dy; // arah pandang (dunia) ke titik tanaman, dan perubahannya per piksel ke kanan / ke bawah
        public float[] patch; // terang dikurangi rata-ratanya
        public float std;
    }

    public struct MotionEstimate
    {
        public float depth; // jarak tanaman sepanjang garis pandang dari kamera rujukan (m)
        public float disparity; // paralaks pada gambar baru (piksel); galat jarak ±1/paralaks
        public float score; // korelasi (maks. 1)
        public float baseline; // pergeseran kamera tegak lurus garis pandang (m)
    }

    public static class DepthFromMotion
    {
        public const int Radius = 6, Step = 2; // 13 x 13 sampel berjarak 2 piksel: ±12 piksel pada gambar 640 x 480
        const int Size = 2 * Radius + 1, Count = Size * Size;
        public const float MinDepth = 0.12f, MaxDepth = 3f;
        public const float MinScore = 0.8f; // korelasi minimal
        const float CandidateScore = 0.5f; // kandidat di garis epipolar sebelum dicari juga di sampingnya
        const int Across = 3; // pose ARCore yang sedikit meleset: dicari juga ±3 piksel tegak lurus garis epipolar
        public const float MinUnique = 0.08f; // selisih minimal dengan kemiripan terbaik kedua di garis epipolar
        public const float MinDisparity = 5f; // paralaks minimal (piksel): galat jarak ±20 %
        public const float MinBaseline = 0.008f; // HP minimal bergeser 8 mm
        public const float MaxTurn = 30f; // beda arah kamera lebih dari ini: bentuk tanaman sudah terlalu berubah
        const float MinStd = 3f; // permukaan polos tidak bisa dicocokkan
        const float PeakGap = 4f; // kemiripan kedua dicari minimal sejauh ini (piksel) dari yang terbaik
        const int MaxSamples = 240;

        /// <summary>Bukti jarak yang membuat label dikunci (lihat ScanController: ±25 titik fitur, atau paralaks ±20 piksel).</summary>
        public const float LockEvidence = 10f;

        /// <summary>Satu jarak dari gerak HP dengan paralaks sebesar ini (piksel, galat ±7 %) sudah boleh dipakai sendiri.</summary>
        public const float StrongDisparity = 14f;

        /// <summary>Alasan [Match] terakhir gagal (diagnostik).</summary>
        public static string LastReject { get; private set; } = "-";

        static readonly float[] Scores = new float[MaxSamples];
        static readonly Vector2[] Centers = new Vector2[MaxSamples];

        /// <summary>
        /// Bagian gambar rujukan di titik tanaman: garis pandang [ray] dari kamera frame [f]. null bila frame tidak
        /// ada, garis pandang bukan dari kamera frame itu, titiknya terlalu dekat tepi gambar, atau permukaannya polos.
        /// </summary>
        public static MotionRef MakeRef(GrayFrame f, Ray ray)
        {
            if (f == null || f.px == null || f.seq < 0) return null;
            if (Vector3.Distance(ray.origin, f.pose.position) > 0.002f) return null;
            if (!CameraImageMap.DirToRaw(f.k, f.rot, Quaternion.Inverse(f.pose.rotation) * ray.direction, out var s)) return null;
            var q = new Vector2(s.x * f.w, s.y * f.h);
            const float ext = Radius * Step + 2f;
            if (q.x < ext || q.y < ext || q.x > f.w - ext || q.y > f.h - ext) return null;

            var patch = new float[Count];
            float sum = 0, sum2 = 0;
            for (int j = 0, i = 0; j < Size; j++)
            for (var c = 0; c < Size; c++, i++)
            {
                var v = Sample(f.px, f.w, q.x + (c - Radius) * Step, q.y + (j - Radius) * Step);
                patch[i] = v;
                sum += v;
                sum2 += v * v;
            }
            var mean = sum / Count;
            var std = Mathf.Sqrt(Mathf.Max(0f, sum2 / Count - mean * mean));
            if (std < MinStd) return null;
            for (var i = 0; i < Count; i++) patch[i] -= mean;

            var d0 = WorldDir(f, q.x, q.y);
            return new MotionRef
            {
                cam = f.pose,
                dir = ray.direction.normalized,
                d0 = d0,
                dx = WorldDir(f, q.x + 1f, q.y) - d0,
                dy = WorldDir(f, q.x, q.y + 1f) - d0,
                patch = patch,
                std = std,
            };
        }

        /// <summary>Cari bagian gambar rujukan [r] di gambar [f] (setelah HP bergeser). true = jarak tanaman ditemukan.</summary>
        public static bool Match(MotionRef r, GrayFrame f, out MotionEstimate e)
        {
            e = default;
            if (r == null || f == null || f.px == null || f.seq < 0) return Reject("tanpa gambar");
            var n = r.dir;
            var c0 = r.cam.position;
            var delta = f.pose.position - c0;
            var baseline = (delta - n * Vector3.Dot(delta, n)).magnitude;
            if (baseline < MinBaseline) return Reject($"geser {baseline * 1000f:0} mm");
            if (Quaternion.Angle(r.cam.rotation, f.pose.rotation) > MaxTurn) return Reject("putar terlalu jauh");
            var inv = Quaternion.Inverse(f.pose.rotation);

            // titik tanaman di tak hingga (arah garis pandang saja) pada gambar baru: paralaks diukur dari titik ini
            if (!ToPixel(f, inv * n, out var inf)) return Reject("di belakang kamera");

            // Bagian garis epipolar (MinDepth..MaxDepth, berjarak sama dalam 1/jarak) yang jatuh di dalam gambar baru.
            const int coarse = 64;
            const float margin = Radius * Step + 2f;
            float w0 = 1f / MinDepth, w1 = 1f / MaxDepth;
            int first = -1, last = -1;
            for (var k = 0; k < coarse; k++)
            {
                var wk = w0 + (w1 - w0) * k / (coarse - 1);
                if (!ToPixel(f, inv * (c0 + n / wk - f.pose.position), out var pk)) continue;
                if (pk.x < margin || pk.y < margin || pk.x > f.w - margin || pk.y > f.h - margin) continue;
                if (first < 0) first = k;
                last = k;
            }
            if (first < 0) return Reject("di luar gambar");
            // satu langkah kasar lebih lebar di kedua ujung (bila masih di depan kamera)
            if (first > 0 && ToPixel(f, inv * (c0 + n / (w0 + (w1 - w0) * (first - 1) / (coarse - 1)) - f.pose.position), out _)) first--;
            if (last < coarse - 1) last++;
            float wNear = w0 + (w1 - w0) * first / (coarse - 1), wFar = w0 + (w1 - w0) * last / (coarse - 1);
            if (!ToPixel(f, inv * (c0 + n / wNear - f.pose.position), out var pNear) ||
                !ToPixel(f, inv * (c0 + n / wFar - f.pose.position), out var pFar)) return Reject("di belakang kamera");
            var length = Vector2.Distance(pNear, pFar);
            if (length < MinDisparity) return Reject("paralaks kecil");

            // kemungkinan jarak berjarak ±1 piksel di gambar baru
            var samples = Mathf.Clamp(Mathf.CeilToInt(length), 8, MaxSamples);
            var dw = (wFar - wNear) / (samples - 1);
            var best = -1;
            var bestScore = -2f;
            for (var i = 0; i < samples; i++)
            {
                var s = Score(r, f, inv, 1f / (wNear + dw * i), Vector2.zero, out Centers[i]);
                Scores[i] = s;
                if (s > bestScore)
                {
                    bestScore = s;
                    best = i;
                }
            }
            if (bestScore < CandidateScore) return Reject($"tidak mirip {bestScore:0.00}");
            if (best <= 0 || best >= samples - 1) return Reject("di ujung rentang"); // jarak di luar rentang

            var second = -2f;
            for (var i = 0; i < samples; i++)
                if (Scores[i] > second && Vector2.Distance(Centers[i], Centers[best]) > PeakGap) second = Scores[i];
            if (bestScore - second < MinUnique) return Reject($"tidak unik {bestScore:0.00}/{second:0.00}"); // pola berulang

            // Pose ARCore yang sedikit meleset menggeser tanaman beberapa piksel keluar dari garis epipolar: di sekitar
            // kandidat terbaik dicari juga di sampingnya (tegak lurus garis). Jaraknya tetap dari posisi di sepanjang garis.
            var along = (Centers[best + 1] - Centers[best - 1]).normalized;
            var across = new Vector2(-along.y, along.x);
            var offset = Vector2.zero;
            int lo = Mathf.Max(1, best - 3), hi = Mathf.Min(samples - 2, best + 3), pick = best;
            for (var o = -Across; o <= Across; o++)
            {
                if (o == 0) continue;
                for (var i = lo; i <= hi; i++)
                {
                    var s = Score(r, f, inv, 1f / (wNear + dw * i), across * o, out _);
                    if (s <= bestScore + 0.01f) continue;
                    bestScore = s;
                    pick = i;
                    offset = across * o;
                }
            }
            if (bestScore < MinScore) return Reject($"tidak mirip {bestScore:0.00}");
            best = pick;

            var disparity = Vector2.Distance(Centers[best], inf);
            if (disparity < MinDisparity) return Reject($"paralaks {disparity:0.0} px");

            // puncak di antara dua sampel (parabola)
            float a, b = bestScore, c;
            if (offset == Vector2.zero)
            {
                a = Scores[best - 1];
                c = Scores[best + 1];
            }
            else
            {
                a = Score(r, f, inv, 1f / (wNear + dw * (best - 1)), offset, out _);
                c = Score(r, f, inv, 1f / (wNear + dw * (best + 1)), offset, out _);
            }
            var den = a - 2f * b + c;
            var shift = den < -1e-6f ? Mathf.Clamp(0.5f * (a - c) / den, -0.5f, 0.5f) : 0f;
            var depth = 1f / (wNear + dw * (best + shift));
            e = new MotionEstimate { depth = depth, disparity = disparity, score = bestScore, baseline = baseline };
            LastReject = "-";
            return true;
        }

        static bool Reject(string why)
        {
            LastReject = why;
            return false;
        }

        /// <summary>
        /// Jarak dari gerak HP digabung. Diutamakan minimal dua jarak yang sepakat (selisih ≤ 8 %): kelompok dengan
        /// bukti terbesar menang, jaraknya rata-rata berbobot paralaks. Bila belum ada yang sepakat, satu jarak
        /// berparalaks besar ([StrongDisparity]) boleh dipakai. Label baru dikunci bila minimal tiga jarak dari
        /// pergeseran HP yang berbeda jauh (paralaks terbesar ≥ 1,4 x terkecil) tetap sepakat: pose ARCore yang sedikit meleset (uji
        /// sintetis: arah kamera 0,6°) menggeser hasil beberapa piksel di sepanjang garis epipolar, dan galat jarak
        /// akibatnya mengecil saat paralaks membesar, sehingga jarak dari pergeseran kecil dan besar tidak sepakat.
        /// Tanpa itu buktinya dibatasi di bawah [LockEvidence] dan tumbuh dengan paralaks: hasil dari pergeseran yang
        /// lebih besar (lebih teliti) tetap bisa menggantikannya.
        /// </summary>
        public static bool Combine(List<MotionEstimate> list, MotionEstimate e, out float depth, out float evidence)
        {
            list.Add(e);
            if (list.Count > 12) list.RemoveAt(0);
            float multi = 0f, multiDepth = 0f, single = 0f, singleDepth = 0f;
            foreach (var a in list)
            {
                float wsum = 0f, dsum = 0f, maxDisp = 0f, minDisp = float.MaxValue;
                var n = 0;
                foreach (var b in list)
                {
                    if (Mathf.Abs(b.depth - a.depth) > 0.08f * a.depth) continue;
                    wsum += b.disparity;
                    dsum += b.depth * b.disparity;
                    maxDisp = Mathf.Max(maxDisp, b.disparity);
                    minDisp = Mathf.Min(minDisp, b.disparity);
                    n++;
                }
                if (n >= 2)
                {
                    var lockable = n >= 3 && maxDisp >= 1.4f * minDisp;
                    var ev = lockable ? maxDisp * 0.5f : Mathf.Min(maxDisp * 0.3f, LockEvidence - 1f);
                    if (ev <= multi) continue;
                    multi = ev;
                    multiDepth = dsum / wsum;
                }
                else if (a.disparity >= StrongDisparity && Mathf.Min(a.disparity * 0.25f, LockEvidence - 1f) > single)
                {
                    single = Mathf.Min(a.disparity * 0.25f, LockEvidence - 1f);
                    singleDepth = a.depth;
                }
            }
            if (multi > 0f)
            {
                depth = multiDepth;
                evidence = multi;
                return true;
            }
            depth = singleDepth;
            evidence = single;
            return single > 0f;
        }

        /// <summary>
        /// Korelasi bagian gambar rujukan dengan gambar [f] bila tanaman berjarak [t] m di garis pandang (digeser
        /// [offset] piksel dari garis epipolar). [center] = titik tanaman di garis epipolar.
        /// </summary>
        static float Score(MotionRef r, GrayFrame f, Quaternion inv, float t, Vector2 offset, out Vector2 center)
        {
            var c0 = r.cam.position;
            var c1 = f.pose.position;
            var n = r.dir;
            // bidang tegak lurus garis pandang sejauh t: titik tanaman dan tetangganya satu piksel ke kanan / ke bawah
            var x0 = c0 + r.d0 * (t / Vector3.Dot(r.d0, n));
            var dX = r.d0 + r.dx;
            var dY = r.d0 + r.dy;
            var x1 = c0 + dX * (t / Vector3.Dot(dX, n));
            var x2 = c0 + dY * (t / Vector3.Dot(dY, n));
            if (!ToPixel(f, inv * (x0 - c1), out center) || !ToPixel(f, inv * (x1 - c1), out var px) ||
                !ToPixel(f, inv * (x2 - c1), out var py)) return -1f;
            var at = center + offset;
            // satu piksel gambar rujukan = ax / ay piksel gambar baru (bentuk bagian gambar ikut berubah)
            var ax = (px - center) * Step;
            var ay = (py - center) * Step;
            var ext = (Mathf.Abs(ax.x) + Mathf.Abs(ay.x)) * Radius + 2f;
            var eyt = (Mathf.Abs(ax.y) + Mathf.Abs(ay.y)) * Radius + 2f;
            if (at.x < ext || at.y < eyt || at.x > f.w - ext || at.y > f.h - eyt) return -1f;

            float sb = 0, sbb = 0, sab = 0;
            var patch = r.patch;
            var i = 0;
            for (var j = -Radius; j <= Radius; j++)
            {
                var row = at + ay * j;
                for (var c = -Radius; c <= Radius; c++, i++)
                {
                    var p = row + ax * c;
                    var v = Sample(f.px, f.w, p.x, p.y);
                    sb += v;
                    sbb += v * v;
                    sab += patch[i] * v;
                }
            }
            var mean = sb / Count;
            var variance = sbb / Count - mean * mean;
            if (variance < 4f) return 0f;
            return sab / (Count * r.std * Mathf.Sqrt(variance));
        }

        /// <summary>Arah pandang kamera frame [f] (ruang lokal kamera) -> piksel gambar [f]. false = di belakang kamera.</summary>
        static bool ToPixel(GrayFrame f, Vector3 local, out Vector2 p)
        {
            p = default;
            if (local.z < 0.03f) return false;
            if (!CameraImageMap.DirToRaw(f.k, f.rot, local, out var s)) return false;
            p = new Vector2(s.x * f.w, s.y * f.h);
            return true;
        }

        /// <summary>Piksel gambar [f] -> arah pandang di ruang dunia (tidak dinormalkan).</summary>
        static Vector3 WorldDir(GrayFrame f, float x, float y) =>
            f.pose.rotation * CameraImageMap.RawToDir(f.k, f.rot, x / f.w, y / f.h);

        /// <summary>Terang di titik (x, y) piksel (pusat piksel di +0,5), interpolasi bilinear. Pemanggil menjaga batas gambar.</summary>
        static float Sample(byte[] px, int w, float x, float y)
        {
            x -= 0.5f;
            y -= 0.5f;
            var x0 = (int)x;
            var y0 = (int)y;
            float fx = x - x0, fy = y - y0;
            var i = y0 * w + x0;
            float a = px[i], b = px[i + 1], c = px[i + w], d = px[i + w + 1];
            var top = a + (b - a) * fx;
            return top + (c + (d - c) * fx - top) * fy;
        }
    }
}
