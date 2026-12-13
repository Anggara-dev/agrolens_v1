// Uji sintetis jarak label dari gerak HP (DepthFromMotion) tanpa HP.
//
// Gambar kamera buatan (bidang Y 640 x 480, intrinsik seperti gambar CPU ARCore, HP tegak) dirender dari beberapa
// posisi kamera: foto padi di "layar laptop" yang dimiringkan, di depan dinding bertekstur. Bagian gambar di titik
// tanaman dicari pada gambar setelah HP digeser, lalu jarak hasilnya dibandingkan dengan jarak sebenarnya. Gambar
// kedua diberi derau dan perubahan terang seperti kamera HP. Kasus yang tidak bisa diukur (HP hanya diputar,
// permukaan polos, pola garis berulang) harus DITOLAK, bukan menghasilkan jarak yang salah. Dua rangkaian gerak
// pelan meniru cara ScanController menggabungkan jarak (DepthFromMotion.Combine) sampai label dikunci.
//
// Menu: AgroLens -> Uji jarak dari gerak HP
// Baris perintah (tanpa -quit; keluar dengan kode 1 bila ada yang gagal):
//   Unity.exe -batchmode -projectPath <proyek> -executeMethod AgroLens.AR.EditorTools.MotionDepthCheck.RunFromCommandLine -logFile <log>
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using UnityEditor;
using UnityEngine;
using UnityEngine.XR.ARSubsystems;
using Debug = UnityEngine.Debug;

namespace AgroLens.AR.EditorTools
{
    public static class MotionDepthCheck
    {
        const int W = 640, H = 480, Rot = 90;
        static readonly XRCameraIntrinsics K = new XRCameraIntrinsics(new Vector2(500f, 500f), new Vector2(322f, 236f), new Vector2Int(W, H));

        [MenuItem("AgroLens/Uji jarak dari gerak HP")]
        static void RunFromMenu()
        {
            var report = Run(out var failed);
            Debug.Log(report);
            EditorUtility.DisplayDialog("Uji jarak dari gerak HP", failed ? "GAGAL, lihat Console" : "Lulus", "OK");
        }

        public static void RunFromCommandLine()
        {
            string report;
            var failed = true;
            try
            {
                report = Run(out failed);
            }
            catch (Exception e)
            {
                report = "ERROR " + e;
            }
            Debug.Log(report);
            EditorApplication.Exit(failed ? 1 : 0);
        }

        enum Expect { Depth, Reject }

        sealed class Scene
        {
            public Vector3 center;
            public Quaternion rot = Quaternion.identity;
            public float halfW = 0.15f, halfH = 0.1f, wallZ = 1.5f;
            public float[] photo;
            public int pw, ph;
            public string surface = "foto"; // foto | polos | garis

            /// <summary>Titik pertama yang terkena garis pandang (d panjang 1): jarak dan terangnya.</summary>
            public bool Hit(Vector3 o, Vector3 d, out float t, out float lum)
            {
                var n = rot * Vector3.back;
                var den = Vector3.Dot(d, n);
                if (Mathf.Abs(den) > 1e-6f)
                {
                    var ts = Vector3.Dot(center - o, n) / den;
                    if (ts > 0f)
                    {
                        var p = o + d * ts - center;
                        var lx = Vector3.Dot(p, rot * Vector3.right);
                        var ly = Vector3.Dot(p, rot * Vector3.up);
                        if (Mathf.Abs(lx) <= halfW && Mathf.Abs(ly) <= halfH)
                        {
                            t = ts;
                            lum = ScreenLum(lx / (2f * halfW) + 0.5f, ly / (2f * halfH) + 0.5f);
                            return true;
                        }
                    }
                }
                t = (wallZ - o.z) / Mathf.Max(1e-6f, d.z);
                var w = o + d * t;
                lum = 60f + 120f * Noise(w.x * 40f, w.y * 40f);
                return d.z > 1e-6f;
            }

            float ScreenLum(float u, float v)
            {
                switch (surface)
                {
                    case "polos": return 128f;
                    case "garis": return 128f + 90f * Mathf.Sin(u * 2f * Mathf.PI * 30f);
                }
                if (photo == null) return 40f + 170f * Noise(u * 60f, v * 40f);
                var x = Mathf.Clamp(u * pw - 0.5f, 0f, pw - 1.001f);
                var y = Mathf.Clamp((1f - v) * ph - 0.5f, 0f, ph - 1.001f);
                int x0 = (int)x, y0 = (int)y;
                float fx = x - x0, fy = y - y0;
                var i = y0 * pw + x0;
                var top = Mathf.Lerp(photo[i], photo[i + 1], fx);
                var bot = Mathf.Lerp(photo[i + pw], photo[i + pw + 1], fx);
                return Mathf.Lerp(top, bot, fy);
            }
        }

        struct Case
        {
            public string name;
            public Expect expect;
            public float depth, tilt, tolerance;
            public Vector3 move, turn;
            public string surface;
            public float gain, offset, noise;
        }

        static string Run(out bool failed)
        {
            failed = false;
            var sb = new StringBuilder("=== Uji jarak label dari gerak HP (DepthFromMotion) ===\n");
            var (photo, pw, ph) = LoadPhoto(320);
            sb.AppendLine(photo == null ? "foto padi tidak ditemukan: memakai tekstur buatan" : $"foto padi {pw}x{ph}");
            var rng = new System.Random(7);

            var cases = new[]
            {
                new Case { name = "layar 45 cm, geser 3 cm", depth = 0.45f, tilt = 15f, move = new Vector3(0.03f, 0.005f, 0f), turn = new Vector3(0f, -2f, 0f), tolerance = 0.05f },
                new Case { name = "layar 30 cm, geser 1,5 cm", depth = 0.30f, tilt = -10f, move = new Vector3(0.015f, 0f, 0.005f), tolerance = 0.05f },
                new Case { name = "layar 80 cm, geser 4 cm, HP miring 8°", depth = 0.80f, tilt = 20f, move = new Vector3(0.04f, -0.01f, 0f), turn = new Vector3(1f, -2f, 8f), tolerance = 0.06f },
                new Case { name = "layar 1,2 m, geser 2 cm (paralaks kecil)", depth = 1.2f, tilt = 0f, move = new Vector3(0.02f, 0f, 0f), tolerance = 0.15f },
                new Case { name = "geser 3 cm ke atas", depth = 0.5f, tilt = 10f, move = new Vector3(0f, 0.03f, 0f), turn = new Vector3(2f, 0f, 0f), tolerance = 0.05f },
                new Case { name = "derau + terang berubah", depth = 0.45f, tilt = 15f, move = new Vector3(0.025f, 0f, 0f), tolerance = 0.06f, gain = 1.2f, offset = -15f, noise = 4f },
                new Case { name = "HP hanya diputar (tanpa geser)", expect = Expect.Reject, depth = 0.45f, tilt = 0f, turn = new Vector3(0f, 5f, 0f) },
                new Case { name = "HP maju 5 mm saja", expect = Expect.Reject, depth = 0.45f, tilt = 0f, move = new Vector3(0.002f, 0f, 0.005f) },
                new Case { name = "permukaan polos", expect = Expect.Reject, depth = 0.45f, tilt = 0f, move = new Vector3(0.03f, 0f, 0f), surface = "polos" },
                new Case { name = "pola garis berulang", expect = Expect.Reject, depth = 0.45f, tilt = 0f, move = new Vector3(0.03f, 0f, 0f), surface = "garis" },
            };

            var target = new Vector2(300f, 262f); // piksel titik tanaman pada gambar rujukan
            var watch = new Stopwatch();
            var calls = 0;
            foreach (var c in cases)
            {
                var sc = new Scene
                {
                    center = new Vector3(0f, 0f, c.depth),
                    rot = Quaternion.Euler(0f, c.tilt, 0f),
                    wallZ = c.depth + 0.6f,
                    photo = photo, pw = pw, ph = ph,
                    surface = c.surface ?? "foto",
                };
                var c0 = new Pose(Vector3.zero, Quaternion.identity);
                var c1 = new Pose(c.move, Quaternion.Euler(c.turn));
                var f0 = Render(sc, c0, 1f, 0f, 2f, rng, 1);
                var f1 = Render(sc, c1, c.gain == 0f ? 1f : c.gain, c.offset, c.noise == 0f ? 2f : c.noise, rng, 0);
                var dir = c0.rotation * CameraImageMap.RawToDir(K, Rot, target.x / W, target.y / H);
                var ray = new Ray(c0.position, dir);
                sc.Hit(c0.position, ray.direction, out var truth, out _);
                var r = DepthFromMotion.MakeRef(f0, ray);
                var ok = false;
                MotionEstimate e = default;
                if (r != null)
                {
                    watch.Start();
                    ok = DepthFromMotion.Match(r, f1, out e);
                    watch.Stop();
                    calls++;
                }
                var err = ok ? Mathf.Abs(e.depth - truth) / truth : 0f;
                bool pass;
                string got;
                if (r == null) got = "tanpa rujukan (permukaan polos)";
                else if (!ok) got = $"ditolak: {DepthFromMotion.LastReject}";
                else got = $"{e.depth:0.000} m (galat {err * 100f:0.0} %, paralaks {e.disparity:0.0} px, skor {e.score:0.00}, geser {e.baseline * 100f:0.0} cm)";
                if (c.expect == Expect.Depth) pass = ok && err <= c.tolerance;
                else pass = !ok || err <= 0.1f; // boleh menolak; bila menjawab, jaraknya tidak boleh salah
                failed |= !pass;
                sb.AppendLine($"[{(pass ? "LULUS" : "GAGAL")}] {c.name}: sebenarnya {truth:0.000} m -> {got}");
            }
            if (calls > 0) sb.AppendLine($"waktu pencocokan rata-rata {watch.Elapsed.TotalMilliseconds / calls:0.0} ms (Editor, bukan HP)");

            failed |= !Sequence(sb, "rangkaian: layar 50 cm, HP digeser pelan ke kanan", 0.5f, 10f, new Vector3(1f, 0.1f, 0f), photo, pw, ph, rng);
            failed |= !Sequence(sb, "rangkaian: daun 35 cm, HP digeser serong", 0.35f, -20f, new Vector3(0.7f, -0.7f, 0.1f), photo, pw, ph, rng);
            // Pose ARCore tidak sempurna (HP lemah): label boleh belum dikunci, tetapi bila dikunci jaraknya harus benar
            // (galat ≤ 10 %), dan label tidak boleh dibuat lebih salah daripada perkiraan awal (0,5 m).
            failed |= !Sequence(sb, "rangkaian: pose bergetar 1,5 mm / 0,25° tiap gambar", 0.45f, 15f, new Vector3(1f, 0.2f, 0f), photo, pw, ph, rng, jitter: 0.0015f, jitterTurn: 0.25f);
            failed |= !Sequence(sb, "rangkaian: arah kamera meleset tetap 0,6°", 0.6f, 0f, new Vector3(0.9f, 0.4f, 0f), photo, pw, ph, rng, bias: new Vector3(0.6f, -0.6f, 0f));
            failed |= !Sequence(sb, "rangkaian: arah meleset 0,4° + getar, layar 1 m", 1.0f, 10f, new Vector3(1f, 0f, 0f), photo, pw, ph, rng, jitter: 0.001f, jitterTurn: 0.15f, bias: new Vector3(0f, 0.4f, 0f));
            sb.AppendLine(failed ? "HASIL: GAGAL" : "HASIL: LULUS");
            return sb.ToString();
        }

        /// <summary>
        /// HP digeser pelan (4 mm per gambar pantauan) dari posisi foto diambil. Jarak digabung seperti ScanController:
        /// label pindah bila buktinya lebih kuat, dikunci pada bukti [DepthFromMotion.LockEvidence].
        /// </summary>
        static bool Sequence(StringBuilder sb, string name, float depth, float tilt, Vector3 way, float[] photo, int pw, int ph, System.Random rng,
            float jitter = 0f, float jitterTurn = 0f, Vector3 bias = default)
        {
            var clean = jitter == 0f && jitterTurn == 0f && bias == Vector3.zero;
            var sc = new Scene { center = new Vector3(0f, 0f, depth), rot = Quaternion.Euler(0f, tilt, 0f), wallZ = depth + 0.6f, photo = photo, pw = pw, ph = ph };
            var c0 = new Pose(Vector3.zero, Quaternion.identity);
            var f0 = Render(sc, c0, 1f, 0f, 2f, rng, 1);
            var ray = new Ray(c0.position, CameraImageMap.RawToDir(K, Rot, 340f / W, 230f / H));
            sc.Hit(c0.position, ray.direction, out var truth, out _);
            var r = DepthFromMotion.MakeRef(f0, ray);
            if (r == null)
            {
                sb.AppendLine($"[GAGAL] {name}: tanpa rujukan");
                return false;
            }
            var list = new List<MotionEstimate>();
            float labelDepth = 0.5f, evidence = 0f; // label awal: perkiraan jarak 0,5 m
            var locked = -1;
            var steps = new StringBuilder();
            for (var i = 1; i <= 12 && locked < 0; i++)
            {
                var pose = new Pose(way.normalized * (0.004f * i), Quaternion.Euler(0f, -0.3f * i, 0.4f * i));
                var f = Render(sc, pose, 1f + 0.01f * i, -i, 3f, rng, 0);
                // pose yang dilaporkan ARCore: getaran acak dan/atau arah yang meleset tetap
                var jt = new Vector3(Gauss(rng), Gauss(rng), Gauss(rng));
                var jr = new Vector3(Gauss(rng), Gauss(rng), Gauss(rng));
                f.pose = new Pose(pose.position + jt * jitter, pose.rotation * Quaternion.Euler(bias + jr * jitterTurn));
                if (!DepthFromMotion.Match(r, f, out var e))
                {
                    steps.Append($" {i * 4}mm:tolak({DepthFromMotion.LastReject})");
                    continue;
                }
                steps.Append($" {i * 4}mm:{e.depth:0.000}");
                if (!DepthFromMotion.Combine(list, e, out var d, out var ev) || ev <= evidence + 0.5f) continue;
                labelDepth = d;
                evidence = ev;
                steps.Append($"[label {d:0.000} bukti {ev:0.0}]");
                if (ev >= DepthFromMotion.LockEvidence) locked = i * 4;
            }
            var err = Mathf.Abs(labelDepth - truth) / truth;
            var start = Mathf.Abs(0.5f - truth) / truth;
            // pose tidak sempurna: tidak pernah dikunci di jarak yang salah, dan label tidak dibuat lebih salah dari perkiraan awal
            var pass = clean ? err <= 0.05f && locked > 0 : (locked < 0 || err <= 0.1f) && err <= Mathf.Max(start, 0.15f) + 1e-3f;
            sb.AppendLine($"[{(pass ? "LULUS" : "GAGAL")}] {name}: sebenarnya {truth:0.000} m -> label {labelDepth:0.000} m " +
                          $"(galat {err * 100f:0.0} %, {(locked > 0 ? $"dikunci setelah geser {locked} mm" : "belum dikunci")})\n   {steps}");
            return pass;
        }

        /// <summary>Gambar terang buatan dari kamera [pose] (2 x 2 sampel per piksel agar tidak bergerigi).</summary>
        static GrayFrame Render(Scene sc, Pose pose, float gain, float offset, float noise, System.Random rng, int seq)
        {
            var g = new GrayFrame { w = W, h = H, px = new byte[W * H], pose = pose, k = K, rot = Rot, seq = seq };
            for (var y = 0; y < H; y++)
            for (var x = 0; x < W; x++)
            {
                var sum = 0f;
                for (var s = 0; s < 4; s++)
                {
                    var d = (pose.rotation * CameraImageMap.RawToDir(K, Rot, (x + 0.25f + 0.5f * (s & 1)) / W, (y + 0.25f + 0.5f * (s >> 1)) / H)).normalized;
                    sum += sc.Hit(pose.position, d, out _, out var lum) ? lum : 0f;
                }
                var v = sum / 4f * gain + offset + noise * Gauss(rng);
                g.px[y * W + x] = (byte)Mathf.Clamp(Mathf.RoundToInt(v), 0, 255);
            }
            return g;
        }

        static float Gauss(System.Random rng)
        {
            var u1 = 1.0 - rng.NextDouble();
            var u2 = rng.NextDouble();
            return (float)(Math.Sqrt(-2.0 * Math.Log(u1)) * Math.Cos(2.0 * Math.PI * u2));
        }

        /// <summary>Derau nilai halus 0..1 (dua skala).</summary>
        static float Noise(float x, float y) => 0.65f * Value(x, y) + 0.35f * Value(x * 2.7f + 13.1f, y * 2.7f + 7.7f);

        static float Value(float x, float y)
        {
            var x0 = Mathf.FloorToInt(x);
            var y0 = Mathf.FloorToInt(y);
            float fx = x - x0, fy = y - y0;
            fx = fx * fx * (3f - 2f * fx);
            fy = fy * fy * (3f - 2f * fy);
            return Mathf.Lerp(Mathf.Lerp(Hash(x0, y0), Hash(x0 + 1, y0), fx), Mathf.Lerp(Hash(x0, y0 + 1), Hash(x0 + 1, y0 + 1), fx), fy);
        }

        static float Hash(int x, int y)
        {
            unchecked
            {
                var h = (uint)(x * 374761393 + y * 668265263);
                h = (h ^ (h >> 13)) * 1274126177u;
                return (h ^ (h >> 16)) / (float)uint.MaxValue;
            }
        }

        /// <summary>Foto padi aplikasi (assets/images/rice_close.jpg) sebagai terang, diperkecil ke lebar [width] piksel.</summary>
        static (float[], int, int) LoadPhoto(int width)
        {
            var path = Path.GetFullPath(Path.Combine(Application.dataPath, "../../../assets/images/rice_close.jpg"));
            if (!File.Exists(path)) return (null, 0, 0);
            var tex = new Texture2D(2, 2);
            try
            {
                if (!tex.LoadImage(File.ReadAllBytes(path))) return (null, 0, 0);
                var src = tex.GetPixels32();
                int sw = tex.width, sh = tex.height;
                var f = Mathf.Max(1, sw / width);
                int w = sw / f, h = sh / f;
                var lum = new float[w * h];
                for (var y = 0; y < h; y++)
                for (var x = 0; x < w; x++)
                {
                    var sum = 0f;
                    for (var j = 0; j < f; j++)
                    for (var i = 0; i < f; i++)
                    {
                        var p = src[(y * f + j) * sw + x * f + i];
                        sum += 0.299f * p.r + 0.587f * p.g + 0.114f * p.b;
                    }
                    lum[(h - 1 - y) * w + x] = sum / (f * f); // GetPixels32 mulai dari baris bawah
                }
                return (lum, w, h);
            }
            finally
            {
                UnityEngine.Object.DestroyImmediate(tex);
            }
        }
    }
}
