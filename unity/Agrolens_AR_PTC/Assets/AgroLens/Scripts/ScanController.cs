// Pengendali Scan AR: menerima hasil dari Flutter, memperbarui HUD, menempel label pada Anchor ARCore,
// membuka lembar detail saat label diketuk, dan menjalankan mode demo bila tidak berada di dalam Flutter.
using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;

namespace AgroLens.AR
{
    public class ScanController : MonoBehaviour
    {
        public Camera arCamera;
        public ARRaycastManager raycaster;
        public FrameStreamer streamer;
        [Tooltip("Jarak label bila tidak ada permukaan yang terdeteksi (meter)")] public float fallbackDistance = 0.5f;
        [Tooltip("Label baru dalam jarak ini memperbarui label lama (meter)")] public float mergeRadius = 0.22f;
        public int maxLabels = 6;
        [Tooltip("Jalankan contoh hasil bila tidak berada di dalam aplikasi Flutter")] public bool demoWhenStandalone = true;

        ScanHud _hud;
        DetailSheet _sheet;
        AgroBridge _bridge;
        readonly List<PlantLabel> _labels = new List<PlantLabel>();
        static readonly List<ARRaycastHit> Hits = new List<ARRaycastHit>();
        readonly List<(Rect, BoxMsg)> _screenBoxes = new List<(Rect, BoxMsg)>();
        Coroutine _demo;
        string _lastTracking;

        bool Demo => _bridge == null || !_bridge.Embedded;

        void Start()
        {
            _bridge = AgroBridge.Instance != null ? AgroBridge.Instance : FindObjectOfType<AgroBridge>();
            if (arCamera == null) arCamera = Camera.main;

            _hud = gameObject.AddComponent<ScanHud>();
            _hud.Build(Demo);
            _sheet = gameObject.AddComponent<DetailSheet>();
            _sheet.Build((RectTransform)_hud.Canvas.transform);

            _hud.BackPressed += () => Send("close");
            _hud.ClearPressed += ClearLabels;
            _hud.Scan2dPressed += () => Send("open2d");
            _sheet.AskPressed += r =>
            {
                Send("ask", r?.id);
                if (Demo) _hud.Toast("Ask AgroLens dibuka di aplikasi Flutter");
            };
            _sheet.Closed += () => { if (streamer != null) streamer.Streaming = true; };

            if (_bridge != null)
            {
                _bridge.SensorReceived += _hud.SetSensor;
                _bridge.FrameResultReceived += OnFrameResult;
                _bridge.ResultReceived += OnResult;
                _bridge.CommandReceived += OnCommand;
            }
            if (Demo && demoWhenStandalone)
            {
                if (Application.isEditor) _hud.SetBackdrop(LoadDemoBackdrop(), arCamera);
                _demo = StartCoroutine(DemoLoop());
            }
        }

        /// <summary>Foto padi dari aset aplikasi Flutter (agrolens_v1/assets/images) sebagai latar mode demo di Editor.</summary>
        public static Texture2D LoadDemoBackdrop()
        {
            var path = System.IO.Path.GetFullPath(System.IO.Path.Combine(Application.dataPath, "../../../assets/images/rice_close.jpg"));
            if (!System.IO.File.Exists(path)) return null;
            var tex = new Texture2D(2, 2) { hideFlags = HideFlags.DontSave };
            return tex.LoadImage(System.IO.File.ReadAllBytes(path)) ? tex : null;
        }

        void OnDestroy()
        {
            if (_bridge == null) return;
            _bridge.FrameResultReceived -= OnFrameResult;
            _bridge.ResultReceived -= OnResult;
            _bridge.CommandReceived -= OnCommand;
            if (_hud != null) _bridge.SensorReceived -= _hud.SetSensor;
        }

        void Update()
        {
            UpdateTracking();
            LayoutLabels();
        }

        // ------------------------------------------------------------------ pesan dari Flutter

        void OnCommand(string cmd)
        {
            switch (cmd)
            {
                case "clear":
                    ClearLabels();
                    break;
                case "pause":
                    if (streamer != null) streamer.Streaming = false;
                    break;
                case "resume":
                    if (streamer != null) streamer.Streaming = true;
                    break;
                case "demo":
                    if (_demo == null) _demo = StartCoroutine(DemoLoop());
                    break;
            }
        }

        void OnFrameResult(FrameResultMsg r)
        {
            _screenBoxes.Clear();
            if (r.boxes != null)
            {
                foreach (var b in r.boxes)
                {
                    var p1 = ImageToScreen(b.x1, b.y1);
                    var p2 = ImageToScreen(b.x2, b.y2);
                    _screenBoxes.Add((Rect.MinMaxRect(Mathf.Min(p1.x, p2.x), Mathf.Min(p1.y, p2.y), Mathf.Max(p1.x, p2.x), Mathf.Max(p1.y, p2.y)), b));
                }
            }
            _hud.SetFrame(r, _screenBoxes);
        }

        void OnResult(ResultMsg r)
        {
            var screen = ImageToScreen(r.u, r.v);
            var (pos, method) = FindPoint(screen);

            PlantLabel label = null;
            foreach (var l in _labels)
            {
                if (l == null) continue;
                if ((!string.IsNullOrEmpty(r.id) && l.Result.id == r.id) || Vector3.Distance(l.transform.position, pos) < mergeRadius)
                {
                    label = l;
                    break;
                }
            }

            string info;
            if (label != null)
            {
                label.Apply(r);
                info = "Label diperbarui";
            }
            else
            {
                var anchorGo = new GameObject("Anchor " + (r.id ?? _labels.Count.ToString()));
                anchorGo.transform.SetPositionAndRotation(pos, Quaternion.identity);
                if (!Demo && ARSession.state >= ARSessionState.SessionTracking) anchorGo.AddComponent<ARAnchor>();
                label = PlantLabel.Create(anchorGo.transform, pos, r, arCamera, OpenDetail);
                label.Method = method;
                _labels.Add(label);
                while (_labels.Count > maxLabels)
                {
                    if (_labels[0] != null) Destroy(_labels[0].transform.parent.gameObject);
                    _labels.RemoveAt(0);
                }
                var d = Vector3.Distance(arCamera.transform.position, pos);
                info = $"Label ditempel ({MethodText(method)}, ±{Theme.Num(d, 2)} m)";
                _bridge?.Send(new OutMsg { type = "placed", id = r.id, method = method, distance = d });
            }

            var title = !string.IsNullOrEmpty(r.title) ? r.title : Theme.NameOf(r.label);
            _hud.MarkPlaced(r.check != null && !string.IsNullOrEmpty(r.check.h) ? $"{title} · {r.check.h}" : title);
            _hud.Toast(info + (r.saved ? " · tersimpan ke Riwayat" : ""));
            _hud.SetLabelCount(_labels.Count);
        }

        // ------------------------------------------------------------------ penempatan

        /// <summary>Titik 3D di tanaman: permukaan, titik fitur, atau kedalaman ARCore; bila tidak ada, ±50 cm di depan kamera.</summary>
        (Vector3, string) FindPoint(Vector2 screen)
        {
            if (!Demo && raycaster != null &&
                raycaster.Raycast(screen, Hits, TrackableType.PlaneWithinPolygon | TrackableType.PlaneEstimated | TrackableType.FeaturePoint | TrackableType.Depth))
            {
                var hit = Hits[0];
                var method = (hit.hitType & TrackableType.Planes) != 0 ? "plane" : (hit.hitType & TrackableType.Depth) != 0 ? "depth" : "point";
                if (hit.distance < 3f) return (hit.pose.position, method);
            }
            var ray = arCamera.ScreenPointToRay(screen);
            return (ray.origin + ray.direction * fallbackDistance, "instant");
        }

        static string MethodText(string m) => m switch
        {
            "plane" => "permukaan",
            "depth" => "kedalaman",
            "point" => "titik fitur",
            _ => "perkiraan jarak",
        };

        /// <summary>
        /// Koordinat 0..1 pada gambar tegak yang dikirim ke Flutter -> piksel layar (y dari bawah).
        /// Latar kamera ARCore memenuhi layar (aspect fill), jadi sisi gambar yang berlebih terpotong di tengah.
        /// </summary>
        Vector2 ImageToScreen(float u, float v)
        {
            float sw = Screen.width, sh = Screen.height;
            var aspect = Demo || streamer == null ? sw / sh : streamer.ImageAspect;
            float iw = aspect, ih = 1f;
            var scale = Mathf.Max(sw / iw, sh / ih);
            float dw = iw * scale, dh = ih * scale;
            var x = (sw - dw) / 2f + u * dw;
            var yTop = (sh - dh) / 2f + v * dh;
            return new Vector2(x, sh - yTop);
        }

        // ------------------------------------------------------------------ label

        void OpenDetail(PlantLabel l)
        {
            if (l == null || l.Result == null) return;
            _sheet.Show(l.Result);
            if (streamer != null) streamer.Streaming = false; // hemat daya selama detail dibuka
            Send("detail", l.Result.id);
        }

        void ClearLabels()
        {
            foreach (var l in _labels)
            {
                if (l != null) Destroy(l.transform.parent.gameObject);
            }
            _labels.Clear();
            _hud.ResetAnalysis();
            _hud.SetLabelCount(0);
            _hud.Toast("Label dibersihkan");
            Send("clear");
        }

        /// <summary>Label terdekat tampil penuh; label yang kartunya tertutup label lain diringkas.</summary>
        void LayoutLabels()
        {
            _labels.RemoveAll(l => l == null);
            if (_labels.Count < 2)
            {
                foreach (var l in _labels) l.Compact = false;
                return;
            }
            var sorted = new List<PlantLabel>(_labels);
            sorted.Sort((a, b) => a.Distance.CompareTo(b.Distance));
            var taken = new List<Rect>();
            foreach (var l in sorted)
            {
                var r = l.ScreenRect;
                var clash = false;
                foreach (var t in taken) clash |= r.Overlaps(t);
                l.Compact = clash;
                if (!clash && r.width > 0) taken.Add(r);
            }
        }

        // ------------------------------------------------------------------ status AR

        void UpdateTracking()
        {
            string text;
            bool ok;
            if (Demo && ARSession.state <= ARSessionState.Ready)
            {
                (text, ok) = ("Mode demo", true);
            }
            else
            {
                (text, ok) = ARSession.state switch
                {
                    ARSessionState.SessionTracking => ("AR siap", true),
                    ARSessionState.SessionInitializing => (ARSession.notTrackingReason switch
                    {
                        NotTrackingReason.InsufficientLight => "Kurang cahaya",
                        NotTrackingReason.ExcessiveMotion => "Gerakan terlalu cepat",
                        NotTrackingReason.InsufficientFeatures => "Arahkan ke area bertekstur",
                        _ => "Gerakkan HP perlahan",
                    }, false),
                    ARSessionState.Unsupported => ("ARCore tidak didukung", false),
                    ARSessionState.NeedsInstall or ARSessionState.Installing => ("Memasang ARCore…", false),
                    _ => ("Menyiapkan AR…", false),
                };
            }
            if (text == _lastTracking) return;
            _lastTracking = text;
            _hud.SetTracking(ok, text);
            if (!Demo) Send("tracking", null, text);
        }

        void Send(string type, string id = null, string text = null) => _bridge?.Send(new OutMsg { type = type, id = id, text = text });

        // ------------------------------------------------------------------ mode demo

        IEnumerator DemoLoop()
        {
            yield return new WaitForSecondsRealtime(0.8f);
            _hud.SetSensor(DemoData.Sensor());
            var results = DemoData.Results();
            var round = 0;
            while (true)
            {
                foreach (var baseResult in results)
                {
                    var r = JsonUtility.FromJson<ResultMsg>(JsonUtility.ToJson(baseResult)); // salinan
                    r.id = baseResult.id + "-" + round;
                    yield return SimulateAnalysis(r);
                    OnResult(r);
                    yield return new WaitForSecondsRealtime(3.2f);
                    while (_sheet.IsOpen) yield return null;
                }
                round++;
                yield return new WaitForSecondsRealtime(2f);
                if (round % 2 == 0) ClearLabels();
            }
        }

        IEnumerator SimulateAnalysis(ResultMsg r)
        {
            var stages = new[] { ("detect", 0f, 0.3f, 0.7f), ("classify", 0.3f, 0.65f, 0.7f), ("validate", 0.65f, 1f, 1.1f) };
            foreach (var (stage, from, to, dur) in stages)
            {
                for (var t = 0f; t < dur; t += Time.unscaledDeltaTime)
                {
                    var jitter = Mathf.Sin(Time.unscaledTime * 7f) * 0.006f;
                    OnFrameResult(new FrameResultMsg
                    {
                        progress = Mathf.Lerp(from, to, t / dur),
                        stage = stage,
                        boxes = stage == "detect" && t < dur * 0.35f ? new BoxMsg[0] : new[] { DemoData.BoxAround(r, jitter) },
                    });
                    yield return null;
                }
            }
        }
    }
}
