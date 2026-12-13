// Pengendali Scan AR: menerima hasil dari Flutter, memperbarui HUD, menempel label pada Anchor ARCore,
// membuka lembar detail saat label diketuk, dan menjalankan mode demo bila tidak berada di dalam Flutter.
//
// Penempatan label (agar label tetap di tanaman yang terdeteksi saat HP digeser):
// 1. Posisi kamera saat frame yang tervalidasi diambil (FrameStreamer.TryGetPose), bukan saat hasil tiba.
// 2. Kedalaman tanaman = kelompok titik fitur ARCore terdekat yang jatuh di dalam kotak objek. Titik fitur
//    dikumpulkan selama ±3 detik terakhir (bukan hanya frame saat itu), jadi titiknya jauh lebih banyak.
//    Bila belum ada: raycast ke titik fitur, lalu ke bidang tegak (mis. layar/dinding tempat gambar padi).
//    Bidang datar (tanah, meja) hanya dipakai bila HP menghadap ke bawah, karena garis pandang yang melewati
//    daun akan menembus ke tanah di belakangnya dan label menjadi terlalu jauh. Bila semuanya belum ada,
//    ditunggu sebentar (titik fitur bertambah saat HP bergerak pelan) sebelum memakai perkiraan jarak.
// 3. Label diikat ke ARAnchor dunia (tidak ke bidang, yang terus diperbarui ARCore), sehingga tetap di titik itu.
// 4. Label TERKUNCI di bagian yang terdeteksi penyakit: hanya jaraknya di garis pandang saat foto diambil yang
//    boleh diperbaiki, dan hanya oleh bukti yang lebih kuat (lebih banyak titik fitur di kotak tanaman, atau jarak
//    dari gerak HP, lihat DepthFromMotion). Jarak yang salah membuat label ikut bergeser saat HP digeser
//    (paralaks): uji di Infinix X6833B, label berjarak perkiraan kadang tidak tetap di tempat. Label dengan jarak
//    perkiraan / sedikit titik terus diperbaiki sampai jaraknya pasti (lalu dikunci) atau [refineMax] detik lewat.
//    Perbaikan digeser halus, sehingga label tampak meluncur ke tanaman, bukan melompat.
// 5. Hasil baru yang jatuh di dekat label lama memperbarui isi label itu dan tidak membuat label kembar. Bila label
//    lama ternyata tampak jauh dari bagian yang baru terdeteksi, label dipindah ke bagian itu (anchor baru).
// 6. Saat pelacakan hilang, label disembunyikan (posisinya tidak dapat dipercaya) dan muncul lagi
//    di tempatnya setelah pelacakan pulih.
// 7. Kunci lokasi: saat ARCore mengoreksi pose kamera/anchor secara mendadak atau kamera bergerak terlalu cepat,
//    label disembunyikan sebentar (tidak tampak "terbang"), lalu muncul lagi di tempatnya (UpdateStability).
using System.Collections;
using System.Collections.Generic;
using Unity.XR.CoreUtils;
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
        [Tooltip("Batas tunggu titik fitur / bidang sebelum memakai perkiraan jarak (detik)")] public float placeTimeout = 2.5f;
        [Tooltip("Jarak label yang belum pasti diperbaiki paling lama selama ini setelah ditempel, lalu dikunci (detik)")] public float refineMax = 25f;
        [Header("Kunci lokasi label")]
        [Tooltip("Kamera dianggap melompat (pelacakan ARCore dikoreksi) bila bergeser lebih dari ini dalam satu frame (meter)")] public float cameraJump = 0.10f;
        [Tooltip("Sama, untuk putaran kamera dalam satu frame (derajat)")] public float cameraJumpTurn = 25f;
        [Tooltip("Anchor dianggap melompat bila ARCore menggesernya lebih dari ini dalam satu frame (meter)")] public float anchorJump = 0.03f;
        [Tooltip("Label disembunyikan selama kecepatan kamera menurut ARCore melebihi ini (m/s)")] public float maxLabelSpeed = 1.2f;
        [Tooltip("Hasil baru sejauh ini (porsi lebar layar) dari label lama yang digabung: label dipindah ke hasil baru")] public float relocateScreen = 0.12f;
        public int maxLabels = 6;
        public int normalFps = 30, ecoFps = 24;
        [Tooltip("Jalankan contoh hasil bila tidak berada di dalam aplikasi Flutter")] public bool demoWhenStandalone = true;

        ScanHud _hud;
        DetailSheet _sheet;
        CoachMarks _coach;
        AgroBridge _bridge;
        bool _flutterPaused, _userPaused;
        readonly List<PlantLabel> _labels = new List<PlantLabel>();
        readonly List<PlantLabel> _shown = new List<PlantLabel>();
        readonly List<Rect> _taken = new List<Rect>();
        static readonly List<ARRaycastHit> Hits = new List<ARRaycastHit>();
        readonly List<(Rect, BoxMsg)> _screenBoxes = new List<(Rect, BoxMsg)>();
        readonly List<float> _depths = new List<float>();
        readonly List<Pending> _pending = new List<Pending>();
        Coroutine _demo;
        string _lastTracking;
        float _lastDepth;

        // kunci lokasi: label disembunyikan sampai [_unstableUntil] bila pose kamera ARCore melompat atau bergerak
        // terlalu cepat (posisi label di layar tidak dapat dipercaya), lalu muncul lagi di tempatnya
        float _unstableUntil;
        Vector3 _prevCamPos;
        Quaternion _prevCamRot;
        bool _hasPrevCam;
        int _dbgCamJumps, _dbgAnchorJumps, _dbgFast, _dbgMoved;
        int _dbgMotionHit, _dbgMotionMiss, _dbgFixed;
        string _dbgMotion = "-";
        int _grayVersion, _motionTurn;

        // Bukti jarak label (PlantLabel.Evidence): perkiraan 0, bidang 4, titik fitur 0,4 per titik, gerak HP setengah
        // paralaksnya (piksel, DepthFromMotion.Combine). Mulai [LockEvidence] (±25 titik, atau paralaks ±20 piksel =
        // galat ±5 %) label dikunci.
        const float LockEvidence = DepthFromMotion.LockEvidence;

        // titik fitur ARCore beberapa detik terakhir (posisi dunia), dikunci dengan id titik dari ARCore
        struct CloudPoint
        {
            public Vector3 pos;
            public float seen, conf;
        }

        // diagnostik (status AR diketuk 5 kali)
        bool _debug;
        float _debugAt;
        int _dbgClouds, _dbgFramePts, _dbgNaN, _dbgShown, _dbgFront;
        string _dbgPlace = "-", _dbgSteps = "-";
        Vector3 _dbgRaw, _dbgP0Cam;
        bool _dbgPoseOk = true, _dbgHasP0;
        ARPlaneManager _planes;
        Transform _trackables; // XROrigin.TrackablesParent: induk titik fitur, bidang, dan hasil raycast ARCore

        const float CloudKeep = 3f; // detik
        const int CloudMax = 900;
        readonly Dictionary<ulong, CloudPoint> _cloud = new Dictionary<ulong, CloudPoint>(1024);
        readonly List<ulong> _cloudDrop = new List<ulong>();
        float _cloudPruneAt, _refineAt;

        class Pending
        {
            public ResultMsg result;
            public Pose cam;
            public MotionRef motion;
            public float since;
            public bool hinted;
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
                _planes = FindObjectOfType<ARPlaneManager>();
                var origin = raycaster.GetComponent<XROrigin>();
                if (origin == null) origin = FindObjectOfType<XROrigin>();
                _trackables = origin != null ? origin.TrackablesParent : null;
            }

            // Laju gambar tetap (hemat baterai dan panas); vSync dimatikan agar targetFrameRate berlaku.
            QualitySettings.vSyncCount = 0;
            Application.targetFrameRate = normalFps;

            _hud = gameObject.AddComponent<ScanHud>();
            _hud.Build(Demo);
            _sheet = gameObject.AddComponent<DetailSheet>();
            _sheet.Build((RectTransform)_hud.Canvas.transform);
            _coach = gameObject.AddComponent<CoachMarks>();
            _coach.Build((RectTransform)_hud.Canvas.transform);

            _hud.BackPressed += () => Send("close");
            _hud.ClearPressed += ClearLabels;
            _hud.HelpPressed += () =>
            {
                _coach.Show();
                UpdateStreaming();
            };
            _hud.PausePressed += () =>
            {
                _userPaused = !_userPaused;
                _hud.SetPaused(_userPaused);
                _hud.Toast(_userPaused ? Loc.T("Analisis dijeda · hemat baterai", "Analysis paused · saving battery") : Loc.T("Analisis dilanjutkan", "Analysis resumed"));
                UpdateStreaming();
            };
            _hud.DetailPressed += OpenResult;
            _hud.DebugToggled += () =>
            {
                _debug = !_debug;
                _hud.SetDebug(_debug ? "…" : null);
            };
            _sheet.AskPressed += r =>
            {
                Send("ask", r?.id);
                if (Demo) _hud.Toast(Loc.T("Tanya AgroLens dibuka di aplikasi Flutter", "Ask AgroLens opens in the Flutter app"));
            };
            _sheet.Closed += UpdateStreaming;
            _coach.Closed += UpdateStreaming;
            if (CoachMarks.FirstRun) _coach.Show();
            UpdateStreaming();

            if (_bridge != null)
            {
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
        }

        void Update()
        {
            UpdateTracking();
            UpdateCloud();
            TryPlacePending();
            RefineLabels();
            UpdateStability();
            UpdateLabelVisibility();
            LayoutLabels();
            UpdateSparkles();
            UpdateDebug();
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
                    _flutterPaused = true;
                    UpdateStreaming();
                    break;
                case "resume":
                    _flutterPaused = false;
                    UpdateStreaming();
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
            if (_sheet != null && _sheet.IsOpen) return; // balasan frame yang terlambat saat lembar detail dibuka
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
            StopAfterResult();
            var camT = arCamera.transform;
            var cam = new Pose(camT.position, camT.rotation);
            if (!Demo && streamer != null && streamer.TryGetPose(r.seq, out var captured)) cam = captured;

            if (Demo)
            {
                var ray = RayFrom(cam, ImageToScreen(r.u, r.v));
                Place(r, cam, ray.GetPoint(fallbackDistance), "instant", null, null);
                return;
            }
            // Hasil untuk objek yang sama dari frame sebelumnya yang belum sempat ditempel: ganti yang lama.
            _pending.RemoveAll(p => p.result.label == r.label);
            // Bagian gambar rujukan diambil sekarang: gambar frame itu hanya disimpan beberapa detik.
            var motion = streamer == null ? null : DepthFromMotion.MakeRef(streamer.GrayOf(r.seq), RayFrom(cam, ImageToScreen(r.u, r.v)));
            _pending.Add(new Pending { result = r, cam = cam, motion = motion, since = Time.unscaledTime });
            while (_pending.Count > 3) _pending.RemoveAt(0);
            TryPlacePending();
        }

        // ------------------------------------------------------------------ penempatan

        void TryPlacePending()
        {
            for (var i = _pending.Count - 1; i >= 0; i--)
            {
                var p = _pending[i];
                var waited = Time.unscaledTime - p.since;
                var timedOut = waited > placeTimeout;
                if (!Resolve(p, timedOut, out var pos, out var method, out var plane))
                {
                    // titik fitur bertambah bila HP digeser pelan (paralaks); tanpa itu label memakai perkiraan jarak
                    if (!p.hinted && waited > 0.6f)
                    {
                        p.hinted = true;
                        _hud.Toast(Loc.T("Mengunci posisi label · geser HP pelan ke kiri-kanan", "Locking the label · move the phone slowly left and right"), placeTimeout);
                    }
                    continue;
                }
                _pending.RemoveAt(i);
                Place(p.result, p.cam, pos, method, plane, p.motion);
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
                // 1. kelompok titik fitur terdekat di dalam kotak objek (paling sesuai dengan tanaman yang terdeteksi)
                if (DepthFromPoints(p.cam, box, 4, out var z, out var count))
                {
                    _resolvedPoints = count;
                    pos = AtDepth(p.cam, ray, z);
                    method = "point";
                    _dbgSteps = $"kotak {count}";
                    return true;
                }
                var trace = $"kotak {_depths.Count}";
                // 2. raycast ke titik fitur sepanjang garis pandang saat frame diambil (hit test ARCore native)
                if (raycaster != null && raycaster.Raycast(ToTrackablesRay(ray), Hits, TrackableType.FeaturePoint))
                {
                    trace += $" · garis {Hits.Count}";
                    foreach (var hit in Hits)
                    {
                        if (hit.distance < 0.08f || hit.distance > 3f) continue;
                        pos = ToCamWorld(hit.pose.position);
                        method = "point";
                        _resolvedPoints = 1;
                        _dbgSteps = trace;
                        return true;
                    }
                }
                else trace += " · garis 0";
                // 2b. hit test ARCore dari titik layar (titik fitur internal ARCore, tidak bergantung pada
                //     ARPointCloudManager); hanya bila HP belum bergeser berarti sejak frame diambil
                var camT = arCamera.transform;
                var still = Vector3.Distance(camT.position, p.cam.position) < 0.04f &&
                            Quaternion.Angle(camT.rotation, p.cam.rotation) < 4f;
                if (!still) trace += " · layar geser";
                if (raycaster != null && still && raycaster.Raycast(screen, Hits, TrackableType.FeaturePoint))
                {
                    trace += $" · layar {Hits.Count}";
                    _dbgSteps = trace;
                    foreach (var hit in Hits)
                    {
                        if (hit.distance < 0.08f || hit.distance > 3f) continue;
                        pos = ToCamWorld(hit.pose.position);
                        method = "point";
                        _resolvedPoints = 1;
                        return true;
                    }
                }
                // 3. bidang: tegak selalu (gambar di layar/dinding); datar hanya bila HP menghadap ke bawah
                if (raycaster != null && raycaster.Raycast(ToTrackablesRay(ray), Hits, TrackableType.PlaneWithinPolygon | TrackableType.PlaneEstimated))
                {
                    var lookingDown = Vector3.Dot(ray.direction, Vector3.down) > 0.7f; // > ±45° ke bawah
                    foreach (var hit in Hits)
                    {
                        if (hit.distance < 0.08f || hit.distance > 3f) continue;
                        var pl = hit.trackable as ARPlane;
                        var vertical = pl != null && pl.alignment == PlaneAlignment.Vertical;
                        if (!vertical && !lookingDown) continue;
                        pos = ToCamWorld(hit.pose.position);
                        plane = pl;
                        method = "plane";
                        _resolvedPoints = 0;
                        _dbgSteps = trace + " · bidang";
                        return true;
                    }
                }
                _dbgSteps = trace;
            }
            if (!timedOut)
            {
                pos = default;
                method = null;
                return false;
            }
            // 3. perkiraan: kedalaman titik fitur yang terlihat di seluruh layar, atau jarak label terakhir
            var depth = DepthFromPoints(p.cam, new Rect(0, 0, Screen.width, Screen.height), 5, out var zAll, out _) ? zAll : _lastDepth;
            pos = AtDepth(p.cam, ray, depth);
            method = "instant";
            _resolvedPoints = 0;
            return true;
        }

        void Place(ResultMsg r, Pose cam, Vector3 pos, string method, ARPlane plane, MotionRef motion)
        {
            var points = method == "point" ? _resolvedPoints : 0;
            var evidence = EvidenceOf(method, points);
            var label = FindNear(r, pos);
            string info;
            var screen = ImageToScreen(r.u, r.v);
            var ray = RayFrom(cam, screen);
            var box = BoxRect(r, screen);
            // Jarak di layar (dilihat dari posisi kamera saat foto diambil) antara label lama dan bagian yang baru
            // terdeteksi. Label lama ditemukan lewat kelas yang sama dalam 40 % lebar layar, jadi bisa saja tidak tepat
            // di bagian itu (mis. kedalamannya dulu hanya perkiraan dan HP sudah bergeser).
            var off = label == null ? 0f
                : Project(cam, label.transform.position, out var oldScreen, out _) ? Vector2.Distance(oldScreen, screen)
                : float.MaxValue; // label lama di belakang kamera saat foto diambil: jelas bukan bagian ini
            if (label != null && off > relocateScreen * Screen.width)
            {
                // Kunci lokasi dipindah ke bagian yang baru terdeteksi: dulu label lama dipertahankan di tempatnya, sehingga
                // hasil yang benar tampil di titik yang salah.
                var oldAnchor = label.transform.parent;
                var (anchorGo, anchor) = NewAnchor(pos, r);
                label.MoveTo(anchorGo.transform, pos);
                label.Anchor = anchor;
                label.SetPlacement(cam, ray, box, method, points, evidence, motion);
                if (oldAnchor != null) Destroy(oldAnchor.gameObject);
                label.Apply(r);
                label.Pulse();
                _dbgMoved++;
                var d = Vector3.Distance(cam.position, pos);
                info = $"{Loc.T("Label dipindah ke bagian yang terdeteksi", "Label moved to the detected spot")} ({MethodText(method)}, ±{Theme.Num(d, 2)} m)";
                _bridge?.Send(new OutMsg { type = "placed", id = r.id, method = method, distance = d });
            }
            else if (label != null)
            {
                // Label sudah menempel di bagian yang terdeteksi: isinya diperbarui. Posisinya tetap, kecuali jarak
                // hasil baru jauh lebih pasti (mis. label lama hanya perkiraan jarak): label digeser halus ke situ.
                label.Apply(r);
                label.Pulse();
                info = Loc.T("Label diperbarui", "Label updated");
                if (evidence > label.Evidence + 1f)
                {
                    label.SetPlacement(cam, ray, box, method, points, evidence, motion);
                    label.SetDepthPosition(pos);
                    _dbgFixed++;
                }
            }
            else
            {
                var (anchorGo, anchor) = NewAnchor(pos, r);
                label = PlantLabel.Create(anchorGo.transform, pos, r, arCamera, OpenDetail);
                label.SetPlacement(cam, ray, box, method, points, evidence, motion);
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
            _dbgPlace = $"{method}·{_resolvedPoints}·{Vector3.Distance(cam.position, pos):0.00}m";

            var title = PlantLabel.TitleOf(r);
            _hud.MarkPlaced(r.check != null && !string.IsNullOrEmpty(r.check.h) ? $"{title} · {r.check.h}" : title);
            _hud.ShowResult(r);
            // jarak masih perkiraan: HP perlu digeser sedikit agar jaraknya bisa diukur (paralaks)
            var hint = label.Evidence < 4f && !label.Locked ? Loc.T(" · geser HP sedikit ke samping agar label pas", " · move the phone slightly sideways to settle the label") : "";
            _hud.Toast(info + (r.saved ? Loc.T(" · tersimpan ke Riwayat", " · saved to History") : "") + hint, hint.Length > 0 ? 3.6f : 2.4f);
            _hud.SetLabelCount(_labels.Count);
        }

        /// <summary>
        /// Anchor dunia (kunci lokasi) di titik label. Tidak ditempel ke bidang: bidang ARCore terus diperbarui dan
        /// digabung, dan anchor yang menempel padanya ikut melompat atau hilang. Anchor dunia tetap di titik itu.
        /// </summary>
        (GameObject, ARAnchor) NewAnchor(Vector3 pos, ResultMsg r)
        {
            var go = new GameObject("Anchor " + (r.id ?? _labels.Count.ToString()));
            go.transform.SetPositionAndRotation(pos, Quaternion.identity);
            ARAnchor anchor = null;
            if (!Demo && Tracking) anchor = go.AddComponent<ARAnchor>();
            return (go, anchor);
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

        int _resolvedPoints; // jumlah titik fitur yang menentukan kedalaman label terakhir yang ditemukan

        /// <summary>
        /// Kedalaman tanaman dari titik fitur ARCore (beberapa detik terakhir) yang tampak di dalam [rect]
        /// (piksel layar) dilihat dari posisi [cam]. Dipilih kelompok titik terdekat yang cukup padat (minimal
        /// seperempat titik): daun di depan menang atas latar di belakangnya (tanah, dinding, meja), dan satu-dua
        /// titik liar di depan tidak menarik label mendekat.
        /// </summary>
        bool DepthFromPoints(Pose cam, Rect rect, int minCount, out float z, out int count)
        {
            z = 0;
            count = 0;
            _depths.Clear();
            foreach (var kv in _cloud)
            {
                var c = kv.Value;
                if (c.conf < 0.1f) continue;
                if (Project(cam, c.pos, out var s, out var d) && d < 4f && rect.Contains(s)) _depths.Add(d);
            }
            var n = _depths.Count;
            if (n < minCount) return false;
            _depths.Sort();
            var need = Mathf.Max(minCount, Mathf.CeilToInt(n * 0.25f));
            var j = 0;
            for (var i = 0; i < n; i++)
            {
                var limit = _depths[i] * 1.25f + 0.02f; // satu kelompok: kedalaman berbeda < 25 %
                if (j < i) j = i;
                while (j < n && _depths[j] <= limit) j++;
                if (j - i < need) continue;
                z = _depths[i + (j - i) / 2]; // median kelompok
                count = j - i;
                return true;
            }
            z = _depths[(int)(n * 0.4f)]; // tidak ada kelompok padat: persentil ke-40
            count = n / 4;
            return true;
        }

        /// <summary>
        /// Titik fitur ARCore frame ini disimpan bersama titik beberapa detik terakhir (id sama = titik yang sama,
        /// posisinya ikut diperbarui ARCore). Lebih banyak titik = kedalaman tanaman lebih tepat.
        /// </summary>
        void UpdateCloud()
        {
            _dbgClouds = _dbgFramePts = _dbgNaN = 0;
            if (pointClouds == null || Demo || !Tracking) return;
            var now = Time.unscaledTime;
            // Titik ARCore berada dalam koordinat sesi (pose awan titik ARCore = identitas). Dipetakan lewat induk
            // kamera (Camera Offset = ruang sesi di dunia kamera); pose awan hanya dipakai bila sah (angka hingga,
            // rotasi ternormalisasi). Uji di HP: titik yang tidak tampak ternyata berposisi NaN dari ARCore (lihat
            // di bawah), bukan salah pemetaan.
            var parent = arCamera.transform.parent;
            var sessionToCam = parent != null ? parent.localToWorldMatrix : Matrix4x4.identity;
            _dbgHasP0 = false;
            foreach (var pc in pointClouds.trackables)
            {
                _dbgClouds++;
                var positions = pc.positions;
                if (!positions.HasValue) continue;
                _dbgFramePts += positions.Value.Length;
                var ids = pc.identifiers;
                var confs = pc.confidenceValues;
                var lp = pc.transform.localPosition;
                var lr = pc.transform.localRotation;
                var poseOk = Finite(lp) && Finite(new Vector3(lr.x, lr.y, lr.z)) && !float.IsNaN(lr.w) &&
                             Mathf.Abs(Quaternion.Dot(lr, lr) - 1f) < 0.01f;
                var m = poseOk ? sessionToCam * Matrix4x4.TRS(lp, lr, Vector3.one) : sessionToCam;
                var pts = positions.Value;
                _dbgPoseOk = poseOk;
                var hasIds = ids.HasValue && ids.Value.Length == pts.Length;
                var hasConf = confs.HasValue && confs.Value.Length == pts.Length;
                for (var i = 0; i < pts.Length; i++)
                {
                    var id = hasIds ? ids.Value[i] : ((ulong)Time.frameCount << 20) | (ulong)i;
                    // Uji di HP (ARCore 1.57): sebagian besar titik dari ARCore berisi NaN. Titik seperti itu
                    // dibuang (dan versi lamanya dihapus) agar tidak mengisi awan titik dengan posisi kosong.
                    if (!Finite(pts[i]))
                    {
                        _dbgNaN++;
                        _cloud.Remove(id);
                        continue;
                    }
                    var conf = hasConf ? confs.Value[i] : 0.5f;
                    if (float.IsNaN(conf) || float.IsInfinity(conf)) conf = 0.5f;
                    _cloud[id] = new CloudPoint { pos = m.MultiplyPoint3x4(pts[i]), seen = now, conf = conf };
                    if (_debug && !_dbgHasP0)
                    {
                        _dbgHasP0 = true;
                        _dbgRaw = pts[i];
                        _dbgP0Cam = arCamera.transform.InverseTransformPoint(m.MultiplyPoint3x4(pts[i]));
                    }
                }
            }
            if (now < _cloudPruneAt && _cloud.Count <= CloudMax) return;
            _cloudPruneAt = now + 0.5f;
            var keep = _cloud.Count > CloudMax ? 1f : CloudKeep;
            _cloudDrop.Clear();
            foreach (var kv in _cloud)
                if (now - kv.Value.seen > keep) _cloudDrop.Add(kv.Key);
            foreach (var id in _cloudDrop) _cloud.Remove(id);
        }

        /// <summary>
        /// Jarak label yang belum pasti diperbaiki sepanjang garis pandang saat foto diambil, hanya oleh bukti yang lebih
        /// kuat: (1) jarak dari gerak HP (bagian gambar rujukan dicari lagi setelah HP bergeser, DepthFromMotion), dan
        /// (2) titik fitur ARCore di kotak tanaman dilihat dari posisi kamera saat foto diambil (titik bertambah saat
        /// HP bergerak). Label dikunci begitu jaraknya pasti ([LockEvidence]) atau setelah [refineMax] detik; setelah
        /// itu hanya ARCore (anchor) yang menjaganya tetap di tempat.
        /// </summary>
        void RefineLabels()
        {
            if (Demo || !Tracking)
            {
                if (streamer != null) streamer.GrayWanted = false;
                return;
            }
            var now = Time.unscaledTime;
            var wanted = false;
            foreach (var l in _labels)
            {
                if (l == null || l.Locked) continue;
                if (l.Evidence >= LockEvidence || now - l.PlacedAt > refineMax)
                {
                    l.Lock();
                    continue;
                }
                if (l.Motion != null) wanted = true;
            }
            if (streamer != null) streamer.GrayWanted = wanted;

            // 1. jarak dari gerak HP, setiap ada gambar kamera baru (±5 kali per detik). Paling banyak 2 label per gambar
            //    (±2 ms per label), bergiliran, agar tampilan kamera tidak tersendat.
            if (streamer != null && streamer.GrayVersion != _grayVersion)
            {
                _grayVersion = streamer.GrayVersion;
                var g = streamer.LatestGray;
                var budget = 2;
                var count = _labels.Count;
                _motionTurn = count == 0 ? 0 : (_motionTurn + 1) % count;
                for (var k = 0; k < count && budget > 0; k++)
                {
                    var l = _labels[(_motionTurn + k) % count];
                    if (l == null || l.Locked || l.Motion == null || !l.gameObject.activeInHierarchy) continue;
                    budget--;
                    if (!DepthFromMotion.Match(l.Motion, g, out var e))
                    {
                        _dbgMotionMiss++;
                        _dbgMotion = DepthFromMotion.LastReject;
                        continue;
                    }
                    _dbgMotionHit++;
                    _dbgMotion = $"{e.depth:0.00}m·{e.disparity:0}px·{e.score:0.00}·{e.baseline * 100f:0.0}cm";
                    if (!DepthFromMotion.Combine(l.Estimates, e, out var depth, out var evidence) || evidence <= l.Evidence + 0.5f) continue;
                    Correct(l, l.PlacedRay.GetPoint(depth), "motion", evidence);
                }
            }

            // 2. titik fitur ARCore di kotak tanaman
            if (now < _refineAt) return;
            _refineAt = now + 0.25f;
            foreach (var l in _labels)
            {
                if (l == null || l.Locked || !l.gameObject.activeInHierarchy) continue;
                if (!DepthFromPoints(l.PlacedFrom, l.PlacedBox, 5, out var z, out var count)) continue;
                var evidence = EvidenceOf("point", count);
                if (evidence <= l.Evidence + 0.5f) continue; // bukti baru belum lebih kuat
                l.DepthPoints = count;
                _dbgPlace = $"halus·{count}·{z:0.00}m";
                Correct(l, AtDepth(l.PlacedFrom, l.PlacedRay, z), "point", evidence);
            }
        }

        /// <summary>Jarak label diganti (digeser halus); dikunci bila sudah pasti.</summary>
        void Correct(PlantLabel l, Vector3 pos, string method, float evidence)
        {
            var shift = Vector3.Distance(l.transform.position, pos);
            l.Method = method;
            l.Evidence = evidence;
            l.SetDepthPosition(pos);
            _lastDepth = Mathf.Clamp(Vector3.Dot(pos - l.PlacedFrom.position, l.PlacedFrom.forward), 0.15f, 3f);
            _dbgFixed++;
            if (evidence >= LockEvidence) l.Lock();
            if (shift < 0.02f || l.CorrectionShown) return;
            l.CorrectionShown = true;
            var d = Vector3.Distance(l.PlacedFrom.position, pos);
            _hud.Toast($"{Loc.T("Posisi label disesuaikan", "Label position adjusted")} ({MethodText(method)}, ±{Theme.Num(d, 2)} m)");
        }

        /// <summary>Bukti jarak dari cara label ditempel (lihat [LockEvidence]).</summary>
        static float EvidenceOf(string method, int points) => method switch
        {
            "point" => Mathf.Min(points, 25) * 0.4f,
            "plane" => 4f,
            _ => 0f,
        };

        /// <summary>Titik fitur yang sedang tampak digambar di HUD selama analisis berjalan.</summary>
        void UpdateSparkles()
        {
            _dbgShown = _dbgFront = 0;
            var show = !Demo && Tracking && !_flutterPaused && !_userPaused && !(_sheet != null && _sheet.IsOpen) && !(_coach != null && _coach.IsOpen);
            _hud.SetSparklesVisible(show);
            if (!show && !_debug) return; // diagnostik tetap menghitung titik saat dijeda (tanpa menggambar)
            var sp = _hud.Sparkles;
            var scale = _hud.Canvas.scaleFactor <= 0 ? 1f : _hud.Canvas.scaleFactor;
            var now = Time.unscaledTime;
            var dim = _labels.Count > 0 || _hud.ResultOpen ? 0.55f : 1f; // label tampil: titik meredup
            if (show) sp.Begin();
            foreach (var kv in _cloud)
            {
                var c = kv.Value;
                var age = now - c.seen;
                if (age > 0.5f) continue; // hanya titik yang sedang terlihat
                var s = arCamera.WorldToScreenPoint(c.pos);
                if (s.z > 0) _dbgFront++;
                if (s.z < 0.08f || s.z > 3f || s.x < 0 || s.y < 0 || s.x > Screen.width || s.y > Screen.height) continue;
                _dbgShown++;
                if (!show) continue;
                var size = Mathf.Clamp(10f / s.z, 8f, 18f); // dekat = lebih besar (termasuk pendar)
                var twinkle = 0.6f + 0.4f * Mathf.Sin(now * 5f + (c.pos.x + c.pos.z) * 37f);
                var alpha = (1f - age * 2f) * Mathf.Lerp(0.45f, 1f, c.conf) * twinkle * dim;
                sp.Add(new Vector2(s.x / scale, s.y / scale), size, alpha);
                if (sp.Full) break;
            }
            if (show) sp.End();
        }

        // ------------------------------------------------------------------ ruang trackable -> ruang kamera

        /// <summary>
        /// Matriks dari ruang dunia trackable ARCore (titik fitur, bidang, hasil raycast; anak
        /// XROrigin.TrackablesParent) ke ruang dunia kamera. Seharusnya identitas, karena XR Origin menyamakan
        /// TrackablesParent dengan induk kamera (Camera Offset) di Application.onBeforeRender; uji di HP memastikan
        /// jaraknya 0. Pemetaan ini tetap dipakai sebagai pengaman agar posisi ARCore selalu sejajar dengan gambar
        /// kamera, apa pun keadaan TrackablesParent.
        /// </summary>
        Matrix4x4 TrackablesToCamWorld()
        {
            var parent = arCamera.transform.parent;
            if (_trackables == null || parent == null) return Matrix4x4.identity;
            return parent.localToWorldMatrix * _trackables.worldToLocalMatrix;
        }

        Vector3 ToCamWorld(Vector3 p) => TrackablesToCamWorld().MultiplyPoint3x4(p);

        Vector3 ToTrackables(Vector3 p) => TrackablesToCamWorld().inverse.MultiplyPoint3x4(p);

        /// <summary>Garis pandang ruang kamera -> ruang trackable (untuk ARRaycastManager).</summary>
        Ray ToTrackablesRay(Ray r)
        {
            var inv = TrackablesToCamWorld().inverse;
            return new Ray(inv.MultiplyPoint3x4(r.origin), inv.MultiplyVector(r.direction));
        }

        /// <summary>Diagnostik di bawah strip sensor: apakah titik fitur ARCore sampai ke Unity, dan cara label ditempel.</summary>
        void UpdateDebug()
        {
            if (!_debug) return;
            var now = Time.unscaledTime;
            if (now < _debugAt) return;
            _debugAt = now + 0.3f;
            var pc = pointClouds == null ? "tidak ada"
                : !pointClouds.enabled ? "mati"
                : pointClouds.subsystem == null ? "tanpa subsistem"
                : pointClouds.subsystem.running ? "jalan" : "berhenti";
            var planes = _planes == null ? -1 : _planes.trackables.count;
            var pause = (_flutterPaused ? "flutter " : "") + (_userPaused ? "tombol" : "");
            _hud.SetDebug($"AR {ARSession.state} · awan titik {pc} ({_dbgClouds}) · titik frame {_dbgFramePts} · simpan {_cloud.Count} · depan {_dbgFront} · tampak {_dbgShown}\n" +
                          $"bidang {planes} · label {_dbgPlace} · frame {FrameSize} · {MotionText} · fps {1f / Mathf.Max(0.001f, Time.smoothDeltaTime):0}" +
                          (pause.Length > 0 ? $" · jeda {pause.Trim()}" : "") +
                          $"\nNaN {_dbgNaN}/{_dbgFramePts} · pose awan {(_dbgPoseOk ? "sah" : "TIDAK SAH")} · " +
                          (_dbgHasP0 ? $"titik sah {V(_dbgRaw)} di kamera {V(_dbgP0Cam)}" : "titik sah -") +
                          $" · langkah {_dbgSteps}\n{MapText}\n" +
                          $"kunci lokasi: lompat kamera {_dbgCamJumps} · anchor {_dbgAnchorJumps} · terlalu cepat {_dbgFast} · label dipindah {_dbgMoved}" +
                          (Time.unscaledTime < _unstableUntil ? " · label disembunyikan" : "") +
                          $"\njarak dari gerak HP: cocok {_dbgMotionHit} · gagal {_dbgMotionMiss} · terakhir {_dbgMotion} · jarak diperbaiki {_dbgFixed} · {LabelState()}");
        }

        static string V(Vector3 v) => $"({v.x:0.00},{v.y:0.00},{v.z:0.00})";

        /// <summary>Diagnostik: cara jarak label terbaru ditentukan, buktinya, dan apakah sudah dikunci.</summary>
        string LabelState()
        {
            for (var i = _labels.Count - 1; i >= 0; i--)
            {
                var l = _labels[i];
                if (l == null) continue;
                return $"label {l.Method} bukti {l.Evidence:0.0}{(l.Locked ? " terkunci" : "")}{(l.Motion == null ? " tanpa rujukan" : "")}";
            }
            return "label -";
        }

        string FrameSize => streamer == null || streamer.LastSize.x == 0 ? "-" : $"{streamer.LastSize.x}×{streamer.LastSize.y}";

        /// <summary>
        /// Diagnostik pemetaan gambar CPU -> layar: intrinsik yang dipakai, dan berapa kali lebih lebar gambar CPU
        /// tampil dengan anggapan lama (aspect fill) dibanding pemetaan intrinsik (1,00 = sama; > 1 = kotak dulu
        /// tampil terlalu jauh dari tengah layar).
        /// </summary>
        string MapText
        {
            get
            {
                if (streamer == null || !streamer.HasIntrinsics) return "peta aspect-fill";
                var k = streamer.Intrinsics;
                var w = ImageToScreen(1f, 0.5f).x - ImageToScreen(0f, 0.5f).x;
                float sw = Screen.width, sh = Screen.height, aspect = streamer.ImageAspect;
                var oldW = aspect * Mathf.Max(sw / aspect, sh);
                return $"peta intrinsik f {k.focalLength.x:0} pp ({k.principalPoint.x:0},{k.principalPoint.y:0}) {k.resolution.x}×{k.resolution.y}" +
                       $" · skala lama {(Mathf.Abs(w) < 1f ? 0f : oldW / w):0.00}×";
            }
        }

        string MotionText => streamer == null ? "gerak -"
            : $"gerak {streamer.ImageMotion:0}°/s (p {streamer.AngularSpeed:0} · g {streamer.LinearSpeed * 100f:0} cm/s)";

        static bool Finite(Vector3 v) => !(float.IsNaN(v.x) || float.IsNaN(v.y) || float.IsNaN(v.z) ||
                                           float.IsInfinity(v.x) || float.IsInfinity(v.y) || float.IsInfinity(v.z));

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
            "motion" => Loc.T("gerak HP", "phone motion"),
            _ => Loc.T("perkiraan jarak", "estimated distance"),
        };

        /// <summary>
        /// Koordinat 0..1 pada gambar tegak yang dikirim ke Flutter -> piksel layar (y dari bawah).
        /// Lewat intrinsik gambar CPU ARCore dan matriks proyeksi kamera AR (CameraImageMap): gambar CPU bisa lebih
        /// sempit daripada latar kamera di layar. Tanpa intrinsik (dan mode demo): gambar dianggap memenuhi layar
        /// (aspect fill), sisi yang berlebih terpotong di tengah.
        /// </summary>
        Vector2 ImageToScreen(float u, float v)
        {
            float sw = Screen.width, sh = Screen.height;
            if (!Demo && streamer != null && streamer.TryImageDir(u, v, out var dir))
            {
                var vp = CameraImageMap.DirToViewport(arCamera.projectionMatrix, dir);
                return new Vector2(vp.x * sw, vp.y * sh);
            }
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
            if (l != null) OpenResult(l.Result);
        }

        void OpenResult(ResultMsg r)
        {
            if (r == null) return;
            _sheet.Show(r);
            _hud.ResetAnalysis(); // kotak deteksi tidak tertinggal di belakang lembar detail
            UpdateStreaming(); // hemat daya selama detail dibuka
            Send("detail", r.id);
        }

        /// <summary>
        /// Gambar kamera hanya dikirim ke Flutter bila tidak ada yang menjeda: halaman lain di atas Scan AR,
        /// tombol jeda, lembar detail, atau panduan. Hemat baterai dan CPU (model tidak berjalan sia-sia).
        /// </summary>
        void UpdateStreaming()
        {
            if (streamer == null) return;
            streamer.Streaming = !(_flutterPaused || _userPaused || (_sheet != null && _sheet.IsOpen) || (_coach != null && _coach.IsOpen));
        }

        /// <summary>
        /// Hasil tervalidasi sudah tiba: identifikasi dihentikan seperti tombol jeda. Gambar kamera tidak lagi
        /// dikirim ke Flutter, kotak deteksi dihapus dan tidak muncul lagi, sehingga yang tampak hanya label AR.
        /// Ketuk tombol tengah untuk memindai tanaman berikutnya.
        /// </summary>
        void StopAfterResult()
        {
            if (_userPaused) return;
            _userPaused = true;
            _hud.SetPaused(true, afterResult: true);
            UpdateStreaming();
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
            _hud.HideResult();
            _hud.SetLabelCount(0);
            _hud.Toast(Loc.T("Label dibersihkan", "Labels cleared"));
            Send("clear");
        }

        /// <summary>
        /// Kunci lokasi label. Label terikat ke anchor dunia, jadi posisinya di layar hanya benar selama pose kamera dan
        /// anchor dari ARCore benar. Uji di HP: saat pelacakan ARCore lemah (sedikit titik fitur, VIO lambat), ARCore
        /// mengoreksi pose kamera atau anchor secara mendadak, dan label tampak bergeser atau melayang cepat di layar.
        /// Sekarang label disembunyikan sebentar bila:
        /// - pose kamera melompat dalam satu frame (lebih dari [cameraJump] atau [cameraJumpTurn], tidak mungkin dari
        ///   gerakan tangan), atau kecepatan kamera menurut ARCore melebihi [maxLabelSpeed];
        /// - anchor label digeser ARCore lebih dari [anchorJump] dalam satu frame.
        /// Label muncul lagi di tempatnya setelah pose kembali tenang, tidak pernah terlihat "terbang".
        /// </summary>
        void UpdateStability()
        {
            if (Demo) return;
            var now = Time.unscaledTime;
            if (!Tracking)
            {
                _hasPrevCam = false;
                foreach (var l in _labels)
                    if (l != null) l.HasAnchorPos = false;
                return;
            }
            var camT = arCamera.transform;
            if (_hasPrevCam)
            {
                // ambang ikut lama frame: saat frame melambat, gerakan wajar per frame juga lebih besar
                var dt = Mathf.Clamp(Time.unscaledDeltaTime, 1f / 60f, 0.25f);
                var moved = Vector3.Distance(camT.position, _prevCamPos);
                var turned = Quaternion.Angle(camT.rotation, _prevCamRot);
                if (moved > Mathf.Max(cameraJump, 2.5f * dt) || turned > Mathf.Max(cameraJumpTurn, 400f * dt))
                {
                    _unstableUntil = now + 0.6f;
                    _dbgCamJumps++;
                }
            }
            _prevCamPos = camT.position;
            _prevCamRot = camT.rotation;
            _hasPrevCam = true;
            if (streamer != null && streamer.LinearSpeed > maxLabelSpeed)
            {
                if (now >= _unstableUntil) _dbgFast++;
                _unstableUntil = Mathf.Max(_unstableUntil, now + 0.3f);
            }
            foreach (var l in _labels)
            {
                if (l == null || l.transform.parent == null) continue;
                var p = l.transform.parent.position;
                if (l.HasAnchorPos && Vector3.Distance(p, l.LastAnchorPos) > anchorJump)
                {
                    l.HoldUntil = now + 0.5f;
                    _dbgAnchorJumps++;
                }
                l.LastAnchorPos = p;
                l.HasAnchorPos = true;
            }
        }

        /// <summary>
        /// Label hanya tampil selama posisinya dapat dipercaya: pelacakan ARCore berjalan, anchor-nya benar-benar
        /// terlacak (Tracking; dulu juga saat Limited, ketika pose anchor tidak diperbarui), dan kunci lokasi tenang.
        /// </summary>
        void UpdateLabelVisibility()
        {
            _labels.RemoveAll(l => l == null);
            var tracking = Demo || Tracking;
            var now = Time.unscaledTime;
            var steady = Demo || now >= _unstableUntil;
            foreach (var l in _labels)
            {
                var a = l.Anchor;
                var anchorOk = a == null || a.trackingState == TrackingState.Tracking;
                var show = tracking && steady && anchorOk && now >= l.HoldUntil;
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
            var shown = _shown; // daftar dipakai ulang: tanpa alokasi memori tiap frame
            shown.Clear();
            foreach (var l in _labels)
                if (l.gameObject.activeSelf && l.ScreenRect.width > 0) shown.Add(l);
            if (shown.Count > 1) shown.Sort(ByDistance);
            var taken = _taken;
            taken.Clear();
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

        static readonly System.Comparison<PlantLabel> ByDistance = (a, b) => a.Distance.CompareTo(b.Distance);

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
            var results = DemoData.Results();
            var round = 0;
            while (true)
            {
                foreach (var baseResult in results)
                {
                    while (_coach.IsOpen || _userPaused) yield return null;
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
