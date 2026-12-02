// Membuat gambar pratinjau tampilan Scan AR (tanpa HP dan tanpa Play Mode), untuk dokumentasi/presentasi.
// Menu AgroLens > Simpan Pratinjau, atau batchmode -executeMethod AgroLens.AR.EditorTools.AgroPreview.CaptureFromCommandLine
// Hasil: Assets/../Preview/scan_ar_*.png (folder Preview tidak ikut ke Unity build).
using System.IO;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR.EditorTools
{
    public static class AgroPreview
    {
        const int W = 1080, H = 2340;

        [MenuItem("AgroLens/Simpan Pratinjau")]
        public static void CaptureAll()
        {
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            var reopen = EditorSceneManager.GetActiveScene().path;
            var dir = Path.GetFullPath(Path.Combine(Application.dataPath, "../Preview"));
            Directory.CreateDirectory(dir);
            Capture(Path.Combine(dir, "scan_ar_1_menganalisis.png"), Mode.Scanning);
            Capture(Path.Combine(dir, "scan_ar_2_label.png"), Mode.Labels);
            Capture(Path.Combine(dir, "scan_ar_3_detail.png"), Mode.Detail);
            Capture(Path.Combine(dir, "scan_ar_4_kemungkinan_lain.png"), Mode.DetailOthers);
            Capture(Path.Combine(dir, "scan_ar_5_panduan.png"), Mode.Coach);
            Debug.Log("[AgroLens] pratinjau disimpan di " + dir);
            if (!Application.isBatchMode && !string.IsNullOrEmpty(reopen)) EditorSceneManager.OpenScene(reopen);
        }

        public static void CaptureFromCommandLine() => CaptureAll();

        enum Mode { Scanning, Labels, Detail, DetailOthers, Coach }

        static void Capture(string path, Mode mode)
        {
            EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
            var rt = new RenderTexture(W, H, 24, RenderTextureFormat.ARGB32) { antiAliasing = 4 };
            var cam = new GameObject("Camera").AddComponent<Camera>();
            cam.clearFlags = CameraClearFlags.SolidColor;
            cam.backgroundColor = Color.black;
            cam.nearClipPlane = 0.05f;
            cam.farClipPlane = 30f;
            cam.fieldOfView = 62f;
            cam.targetTexture = rt;
            cam.transform.position = new Vector3(0, 0.25f, 0);
            cam.transform.rotation = Quaternion.Euler(12, 0, 0);

            var root = new GameObject("Preview");
            var hud = root.AddComponent<ScanHud>();
            hud.Build(false);
            hud.Canvas.renderMode = RenderMode.ScreenSpaceCamera;
            hud.Canvas.worldCamera = cam;
            hud.Canvas.planeDistance = 0.2f;
            hud.SetBackdrop(ScanController.LoadDemoBackdrop(), cam);
            hud.SetSensor(DemoData.Sensor());
            hud.SetTracking(true, "AR siap");
            var results = DemoData.Results();
            Canvas.ForceUpdateCanvases();

            if (mode == Mode.Coach)
            {
                hud.ForceState(0.1f, "detect", "Mendeteksi tanaman…");
                var coach = root.AddComponent<CoachMarks>();
                coach.Build((RectTransform)hud.Canvas.transform);
                coach.ShowImmediate();
            }
            else if (mode == Mode.Scanning)
            {
                var box = DemoData.BoxAround(results[0], 0);
                float sx = W, sy = H; // koordinat layar pratinjau (y dari bawah)
                var rect = Rect.MinMaxRect(box.x1 * sx, sy - box.y2 * sy, box.x2 * sx, sy - box.y1 * sy);
                ScanHud.SafeAreaOverride = new Rect(0, 0, W, H);
                hud.SetFrame(new FrameResultMsg { progress = 0.72f, stage = "validate" }, new[] { (rect, box) });
                hud.ForceState(0.72f, "validate", "Memastikan hasil stabil…");
                hud.SetLabelCount(0);
                // titik fitur ARCore contoh: berkumpul di daun dalam kotak, sebagian kecil di luar
                var scale = hud.Canvas.scaleFactor <= 0 ? 1f : hud.Canvas.scaleFactor;
                var rnd = new System.Random(7);
                var sp = hud.Sparkles;
                sp.Begin();
                for (var i = 0; i < 70; i++)
                {
                    var inBox = i < 55;
                    var x = inBox ? Mathf.Lerp(rect.xMin, rect.xMax, (float)rnd.NextDouble()) : (float)rnd.NextDouble() * W;
                    var y = inBox ? Mathf.Lerp(rect.yMin, rect.yMax, (float)rnd.NextDouble()) : (float)(0.3 + rnd.NextDouble() * 0.4) * H;
                    sp.Add(new Vector2(x / scale, y / scale), 9f + (float)rnd.NextDouble() * 9f, 0.35f + (float)rnd.NextDouble() * 0.65f);
                }
                sp.End();
                hud.SetSparklesVisible(true);
            }
            else
            {
                var a = PlantLabel.Create(null, new Vector3(0.03f, 0.02f, 0.62f), results[0], cam, null);
                var b = PlantLabel.Create(null, new Vector3(-0.2f, -0.06f, 1.25f), results[1], cam, null);
                a.SetCamera(cam);
                b.SetCamera(cam);
                hud.SetLabelCount(2);
                hud.ForceState(1f, "placed", "Hawar Daun Bakteri · Didukung sensor");
                hud.ForceToast("Label ditempel (permukaan, ±0,62 m) · tersimpan ke Riwayat");
                hud.ShowResult(results[0], immediate: true);
                for (var i = 0; i < 3; i++)
                {
                    Canvas.ForceUpdateCanvases();
                    a.Tick(1.15f);
                    b.Tick(1.15f);
                }
                if (mode == Mode.Detail || mode == Mode.DetailOthers)
                {
                    var sheet = root.AddComponent<DetailSheet>();
                    sheet.Build((RectTransform)hud.Canvas.transform);
                    Canvas.ForceUpdateCanvases();
                    if (mode == Mode.Detail) sheet.ShowImmediate(results[1]);
                    else sheet.ShowImmediate(results[0], 0f); // hawar daun bakteri, digulir ke bawah
                }
            }

            hud.Animate(1.15f, 10f); // dt besar: transparansi langsung ke nilai akhir
            for (var i = 0; i < 3; i++)
            {
                Canvas.ForceUpdateCanvases();
                foreach (var lg in Object.FindObjectsOfType<LayoutGroup>()) LayoutRebuilder.ForceRebuildLayoutImmediate((RectTransform)lg.transform);
            }

            cam.Render();
            var prev = RenderTexture.active;
            RenderTexture.active = rt;
            var tex = new Texture2D(W, H, TextureFormat.RGB24, false);
            tex.ReadPixels(new Rect(0, 0, W, H), 0, 0);
            tex.Apply();
            RenderTexture.active = prev;
            File.WriteAllBytes(path, tex.EncodeToPNG());
            Object.DestroyImmediate(tex);
            cam.targetTexture = null;
            rt.Release();
        }
    }
}
