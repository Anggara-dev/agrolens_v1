// Pengendali Scan AR: menerima hasil dari Flutter, memperbarui HUD, menempel label pada Anchor ARCore,
// membuka lembar detail saat label diketuk, dan menjalankan mode demo bila tidak berada di dalam Flutter.
//
// Penempatan label (agar label tetap di tanaman yang terdeteksi saat HP digeser):
// 1. Posisi kamera saat frame yang tervalidasi diambil (FrameStreamer.TryGetPose), bukan saat hasil tiba.
// 2. Kedalaman tanaman = median titik fitur ARCore yang jatuh di dalam kotak objek; bila belum ada,
//    raycast ke bidang/titik fitur. Bila keduanya belum ada, ditunggu sebentar (titik fitur bertambah
//    saat HP bergerak pelan) sebelum memakai perkiraan jarak.
// 3. Label diikat ke ARAnchor (pada bidang bila kena bidang), sehingga ARCore terus mengoreksi posisinya.
// 4. Hasil baru yang jatuh di dekat label lama memperbarui label itu, bukan membuat label kembar.
// 5. Saat pelacakan hilang, label disembunyikan (posisinya tidak dapat dipercaya) dan muncul lagi
//    di tempatnya setelah pelacakan pulih.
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
        public ARPointCloudManager pointClouds;
        public ARAnchorManager anchors;
        public FrameStreamer streamer;
        [Tooltip("Jarak label bila tidak ada titik fitur sama sekali (meter)")] public float fallbackDistance = 0.5f;
        [Tooltip("Label baru dalam jarak ini memperbarui label lama (meter)")] public float mergeRadius = 0.25f;
        [Tooltip("Label baru dalam jarak layar ini (porsi lebar layar) memperbarui label lama")] public float mergeScreen = 0.2f;
        [Tooltip("Sama, untuk label dengan hasil (kelas) yang sama: satu label per tanaman")] public float mergeScreenSameLabel = 0.4f;
        [Tooltip("Batas tunggu titik fitur / bidang sebelum memakai perkiraan jarak (detik)")] public float placeTimeout = 1.5f;
        public int maxLabels = 6;
        public int normalFps = 30, ecoFps = 24;
        [Tooltip("Jalankan contoh hasil bila tidak berada di dalam aplikasi Flutter")] public bool demoWhenStandalone = true;

        ScanHud _hud;
        DetailSheet _sheet;
        AgroBridge _bridge;
        readonly List<PlantLabel> _labels = new List<PlantLabel>();
        static readonly List<ARRaycastHit> Hits = new List<ARRaycastHit>();
        readonly List<(Rect, BoxMsg)> _screenBoxes = new List<(Rect, BoxMsg)>();
        readonly List<float> _depths = new List<float>();
        readonly List<Pending> _pending = new List<Pending>();
        Coroutine _demo;
        string _lastTracking;
        float _lastDepth;

        class Pending
        {
            public ResultMsg result;
            public Pose cam;
            public float since;
        }

        bool Demo => _bridge == null || !_bridge.Embedded;
        bool Tracking => ARSession.state == ARSessionState.SessionTracking;

        void Start()
        {
            _bridge = AgroBridge.Instance != null ? AgroBridge.Instance : FindObjectOfType<AgroBridge>();
            if (arCamera == null) arCamera = Camera.main;
            _lastDepth = fallbackDistance;

            // Titik fitur dibutuhkan untuk menaruh label pada kedalaman tanaman yang benar
            // (scene lama belum memilikinya). Tanpa prefab: tidak ada titik yang digambar.
            if (raycaster != null)
            {
                if (pointClouds == null) pointClouds = FindObjectOfType<ARPointCloudManager>();
                if (pointClouds == null) pointClouds = raycaster.gameObject.AddComponent<ARPointCloudManager>();
                if (anchors == null) anchors = FindObjectOfType<ARAnchorManager>();
            }

            // Laju gambar tetap (hemat baterai dan panas); vSync dimatikan agar targetFrameRate berlaku.
            QualitySettings.vSyncCount = 0;
            Application.targetFrameRate = normalFps;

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
                if (Demo) _hud.Toast(Loc.T("Tanya AgroLens dibuka di aplikasi Flutter", "Ask AgroLens opens in the Flutter app"));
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
            TryPlacePending();
            UpdateLabelVisibility();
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
                case "eco": // HP panas / memori menipis: frame lebih jarang, laju gambar lebih rendah
                    if (streamer != null) streamer.Eco = true;
                    Application.targetFrameRate = ecoFps;
                    break;
                case "normal":
                    if (streamer != null) streamer.Eco = false;
                    Application.targetFrameRate = normalFps;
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
            var camT = arCamera.transform;
            var cam = new Pose(camT.position, camT.rotation);
            if (!Demo && streamer != null && streamer.TryGetPose(r.seq, out var captured)) cam = captured;

            if (Demo)
            {
                var ray = RayFrom(cam, ImageToScreen(r.u, r.v));
                Place(r, cam, ray.GetPoint(fallbackDistance), "instant", null);
                return;
            }
            // Hasil untuk objek yang sama dari frame sebelumnya yang belum sempat ditempel: ganti yang lama.
            _pending.RemoveAll(p => p.result.label == r.label);
            _pending.Add(new Pending { result = r, cam = cam, since = Time.unscaledTime });
            while (_pending.Count > 3) _pending.RemoveAt(0);
            TryPlacePending();
        }

        // ------------------------------------------------------------------ penempatan

        void TryPlacePending()
        {
            for (var i = _pending.Count - 1; i >= 0; i--)
            {
                var p = _pending[i];
                var timedOut = Time.unscaledTime - p.since > placeTimeout;
                if (!Resolve(p, timedOut, out var pos, out var method, out var plane)) continue;
                _pending.RemoveAt(i);
                Place(p.result, p.cam, pos, method, plane);
            }
        }

        /// <summary>Titik 3D tanaman untuk hasil yang menunggu ditempel. false = tunggu frame berikutnya.</summary>
        bool Resolve(Pending p, bool timedOut, out Vector3 pos, out string method, out ARPlane plane)
        {
            plane = null;
            var screen = ImageToScreen(p.result.u, p.result.v);
            var ray = RayFrom(p.cam, screen);
            var box = BoxRect(p.result, screen);

            if (Tracking)
            {
                // 1. titik fitur ARCore di dalam kotak objek (paling sesuai dengan tanaman yang terdeteksi)
                if (DepthFromPoints(p.cam, box, 3, out var z))
                {
                    pos = AtDepth(p.cam, ray, z);
                    method = "point";
                    return true;
                }
                // 2. raycast ke bidang / titik fitur sepanjang garis pandang saat frame diambil
                if (raycaster != null && raycaster.Raycast(ray, Hits, TrackableType.PlaneWithinPolygon | TrackableType.PlaneEstimated | TrackableType.FeaturePoint))
                {
                    foreach (var hit in Hits)
                    {
                        if (hit.distance > 3f) continue;
                        pos = hit.pose.position;
                        var isPlane = (hit.hitType & TrackableType.Planes) != 0;
                        plane = isPlane ? hit.trackable as ARPlane : null;
                        method = isPlane ? "plane" : "point";
                        return true;
                    }
                }
            }
            if (!timedOut)
            {
                pos = default;
                method = null;
                return false;
            }
            // 3. perkiraan: kedalaman titik fitur yang terlihat di seluruh layar, atau jarak label terakhir
            var depth = DepthFromPoints(p.cam, new Rect(0, 0, Screen.width, Screen.height), 5, out var zAll) ? zAll : _lastDepth;
            pos = AtDepth(p.cam, ray, depth);
            method = "instant";
            return true;
        }

        void Place(ResultMsg r, Pose cam, Vector3 pos, string method, ARPlane plane)
        {
            var label = FindNear(r, pos);
            string info;
            if (label != null)
            {
                label.Apply(r);
                info = Loc.T("Label diperbarui", "Label updated");
            }
            else
            {
                ARAnchor anchor = null;
                if (!Demo && plane != null && anchors != null) anchor = anchors.AttachAnchor(plane, new Pose(pos, Quaternion.identity));
                GameObject anchorGo;
                if (anchor != null)
                {
                    anchorGo = anchor.gameObject;
                }
                else
                {
                    anchorGo = new GameObject("Anchor " + (r.id ?? _labels.Count.ToString()));
                    anchorGo.transform.SetPositionAndRotation(pos, Quaternion.identity);
                    if (!Demo && Tracking) anchor = anchorGo.AddComponent<ARAnchor>();
                }
                label = PlantLabel.Create(anchorGo.transform, pos, r, arCamera, OpenDetail);
                label.Method = method;
                label.Anchor = anchor;
                _labels.Add(label);
                while (_labels.Count > maxLabels)
                {
                    if (_labels[0] != null) Destroy(_labels[0].transform.parent.gameObject);
                    _labels.RemoveAt(0);
                }
                var d = Vector3.Distance(cam.position, pos);
                info = $"{Loc.T("Label ditempel", "Label placed")} ({MethodText(method)}, ±{Theme.Num(d, 2)} m)";
                _bridge?.Send(new OutMsg { type = "placed", id = r.id, method = method, distance = d });
            }
            if (method != "instant") _lastDepth = Mathf.Clamp(Vector3.Dot(pos - cam.position, cam.forward), 0.15f, 3f);

            var title = PlantLabel.TitleOf(r);
            _hud.MarkPlaced(r.check != null && !string.IsNullOrEmpty(r.check.h) ? $"{title} · {r.check.h}" : title);
            _hud.Toast(info + (r.saved ? Loc.T(" · tersimpan ke Riwayat", " · saved to History") : ""));
            _hud.SetLabelCount(_labels.Count);
        }

        /// <summary>Label lama untuk tanaman yang sama: id sama, dekat di ruang 3D, atau berimpit di layar pada kedalaman serupa.</summary>
        PlantLabel FindNear(ResultMsg r, Vector3 pos)
        {
            var b = arCamera.WorldToScreenPoint(pos);
            PlantLabel best = null;
            var bestD = float.MaxValue;
            foreach (var l in _labels)
            {
                if (l == null) continue;
                if (!string.IsNullOrEmpty(r.id) && l.Result.id == r.id) return l;
                var lp = l.transform.position;
                var d3 = Vector3.Distance(lp, pos);
                var same = l.Result != null && l.Result.label == r.label;
                var near = d3 < (same ? mergeRadius * 1.6f : mergeRadius);
                if (!near && b.z > 0)
                {
                    var a = arCamera.WorldToScreenPoint(lp);
                    var maxScreen = (same ? mergeScreenSameLabel : mergeScreen) * Screen.width;
                    near = a.z > 0 && Vector2.Distance(a, b) < maxScreen && Mathf.Abs(a.z - b.z) < (same ? 0.5f : 0.4f);
                }
                if (near && d3 < bestD)
                {
                    best = l;
                    bestD = d3;
                }
            }
            return best;
        }

        /// <summary>Garis pandang dari posisi kamera [cam] melalui titik layar [screen] (proyeksi kamera AR saat ini).</summary>
        Ray RayFrom(Pose cam, Vector2 screen)
        {
            var r = arCamera.ScreenPointToRay(screen);
            var local = Quaternion.Inverse(arCamera.transform.rotation) * r.direction;
            return new Ray(cam.position, cam.rotation * local);
        }

        /// <summary>Titik pada garis pandang yang berada [z] meter di depan kamera.</summary>
        static Vector3 AtDepth(Pose cam, Ray ray, float z)
        {
            var along = Mathf.Max(0.2f, Vector3.Dot(ray.direction, cam.forward));
            return ray.GetPoint(z / along);
        }

        /// <summary>Titik dunia -> piksel layar dan kedalaman, dilihat dari posisi kamera [cam].</summary>
        bool Project(Pose cam, Vector3 world, out Vector2 screen, out float z)
        {
            var local = Quaternion.Inverse(cam.rotation) * (world - cam.position);
            z = local.z;
            screen = default;
            if (z < 0.05f) return false;
            var ndc = arCamera.projectionMatrix.MultiplyPoint(new Vector3(local.x, local.y, -local.z));
            screen = new Vector2((ndc.x + 1f) * 0.5f * Screen.width, (ndc.y + 1f) * 0.5f * Screen.height);
            return true;
        }

        /// <summary>
        /// Kedalaman tanaman dari titik fitur ARCore yang tampak di dalam [rect] (piksel layar) dari posisi [cam].
        /// Persentil ke-40 (sedikit ke depan dari median): titik latar di belakang daun tidak menarik label menjauh.
        /// </summary>
        bool DepthFromPoints(Pose cam, Rect rect, int minCount, out float z)
        {
            z = 0;
            if (pointClouds == null) return false;
            _depths.Clear();
            foreach (var pc in pointClouds.trackables)
            {
                var positions = pc.positions;
                if (!positions.HasValue) continue;
                var t = pc.transform;
                var pts = positions.Value;
                for (var i = 0; i < pts.Length; i++)
                {
                    if (Project(cam, t.TransformPoint(pts[i]), out var s, out var d) && d < 4f && rect.Contains(s)) _depths.Add(d);
                }
            }
            if (_depths.Count < minCount) return false;
            _depths.Sort();
            z = _depths[(int)(_depths.Count * 0.4f)];
            return true;
        }

        /// <summary>Kotak objek di layar (piksel); minimal 16 % lebar layar agar cukup titik fitur yang tertangkap.</summary>
        Rect BoxRect(ResultMsg r, Vector2 center)
        {
            var min = Screen.width * 0.16f;
            Rect rect;
            if (r.HasBox)
            {
                var p1 = ImageToScreen(r.bx1, r.by1);
                var p2 = ImageToScreen(r.bx2, r.by2);
                rect = Rect.MinMaxRect(Mathf.Min(p1.x, p2.x), Mathf.Min(p1.y, p2.y), Mathf.Max(p1.x, p2.x), Mathf.Max(p1.y, p2.y));
                // kotak besar dipersempit ke bagian tengah agar latar di tepi kotak tidak ikut terhitung
                rect = Rect.MinMaxRect(Mathf.Lerp(rect.xMin, rect.center.x, 0.2f), Mathf.Lerp(rect.yMin, rect.center.y, 0.2f),
                    Mathf.Lerp(rect.xMax, rect.center.x, 0.2f), Mathf.Lerp(rect.yMax, rect.center.y, 0.2f));
            }
            else
            {
                rect = new Rect(center.x - min, center.y - min, min * 2, min * 2);
            }
            if (rect.width < min) rect = Rect.MinMaxRect(rect.center.x - min / 2, rect.yMin, rect.center.x + min / 2, rect.yMax);
            if (rect.height < min) rect = Rect.MinMaxRect(rect.xMin, rect.center.y - min / 2, rect.xMax, rect.center.y + min / 2);
            return rect;
        }

        static string MethodText(string m) => m switch
        {
            "plane" => Loc.T("permukaan", "surface"),
            "depth" => Loc.T("kedalaman", "depth"),
            "point" => Loc.T("titik fitur", "feature point"),
            _ => Loc.T("perkiraan jarak", "estimated distance"),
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
            _pending.Clear();
            _hud.ResetAnalysis();
            _hud.SetLabelCount(0);
            _hud.Toast(Loc.T("Label dibersihkan", "Labels cleared"));
            Send("clear");
        }

        /// <summary>Label hanya tampil selama posisinya dapat dipercaya (pelacakan ARCore dan anchor aktif).</summary>
        void UpdateLabelVisibility()
        {
            _labels.RemoveAll(l => l == null);
            var tracking = Demo || Tracking;
            foreach (var l in _labels)
            {
                var a = l.Anchor;
                var show = tracking && (a == null || a.trackingState != TrackingState.None);
                if (l.gameObject.activeSelf != show) l.gameObject.SetActive(show);
            }
        }

        /// <summary>
        /// Label terdekat tampil penuh; label yang kartunya tertutup label lain diringkas, dan yang tetap
        /// banyak tertutup setelah diringkas disembunyikan kartunya (cincin di tanaman tetap tampil).
        /// Bidik pindai memudar bila ada label di area bidik agar tidak menimpa kartu.
        /// </summary>
        void LayoutLabels()
        {
            var shown = new List<PlantLabel>();
            foreach (var l in _labels)
                if (l.gameObject.activeSelf && l.ScreenRect.width > 0) shown.Add(l);
            shown.Sort((a, b) => a.Distance.CompareTo(b.Distance));
            var taken = new List<Rect>();
            var reticle = _hud.ReticleScreenRect;
            var overReticle = false;
            foreach (var l in shown)
            {
                var r = l.ScreenRect;
                var clash = false;
                foreach (var t in taken) clash |= r.Overlaps(t);
                l.Compact = clash;
                if (!clash)
                {
                    taken.Add(r);
                    l.Hidden = false;
                }
                else
                {
                    var covered = 0f;
                    foreach (var t in taken) covered = Mathf.Max(covered, OverlapArea(r, t));
                    l.Hidden = covered > 0.35f * r.width * r.height;
                }
                if (!l.Hidden && r.Overlaps(reticle)) overReticle = true;
            }
            _hud.LabelOverReticle = overReticle;
        }

        static float OverlapArea(Rect a, Rect b)
        {
            var w = Mathf.Min(a.xMax, b.xMax) - Mathf.Max(a.xMin, b.xMin);
            var h = Mathf.Min(a.yMax, b.yMax) - Mathf.Max(a.yMin, b.yMin);
            return w > 0 && h > 0 ? w * h : 0;
        }

        // ------------------------------------------------------------------ status AR

        void UpdateTracking()
        {
            string text;
            bool ok;
            if (Demo && ARSession.state <= ARSessionState.Ready)
            {
                (text, ok) = (Loc.T("Mode demo", "Demo mode"), true);
            }
            else
            {
                (text, ok) = ARSession.state switch
                {
                    ARSessionState.SessionTracking => (Loc.T("AR siap", "AR ready"), true),
                    ARSessionState.SessionInitializing => (ARSession.notTrackingReason switch
                    {
                        NotTrackingReason.InsufficientLight => Loc.T("Kurang cahaya", "Too dark"),
                        NotTrackingReason.ExcessiveMotion => Loc.T("Gerakan terlalu cepat", "Moving too fast"),
                        NotTrackingReason.InsufficientFeatures => Loc.T("Arahkan ke area bertekstur", "Aim at a textured area"),
                        _ => Loc.T("Gerakkan HP perlahan", "Move the phone slowly"),
                    }, false),
                    ARSessionState.Unsupported => (Loc.T("ARCore tidak didukung", "ARCore not supported"), false),
                    ARSessionState.NeedsInstall or ARSessionState.Installing => (Loc.T("Memasang ARCore…", "Installing ARCore…"), false),
                    _ => (Loc.T("Menyiapkan AR…", "Preparing AR…"), false),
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
