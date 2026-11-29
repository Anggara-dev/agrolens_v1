// HUD layar Scan AR: bilah atas, data sensor IoT, bidik pindai beranimasi, kotak deteksi, panel analisis
// (cincin progres + tahapan), notifikasi singkat, dan bilah bawah. Semua dibangun lewat kode.
using System;
using System.Collections.Generic;
using TMPro;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    public class ScanHud : MonoBehaviour
    {
        public event Action BackPressed, ClearPressed, Scan2dPressed;

        public Canvas Canvas { get; private set; }
        public RectTransform Root { get; private set; }

        /// <summary>Ada kartu label di area bidik: bidik memudar agar tidak menimpa kartu.</summary>
        public bool LabelOverReticle { get; set; }

        /// <summary>Area bidik pindai di layar (piksel, y dari bawah).</summary>
        public Rect ReticleScreenRect
        {
            get
            {
                if (_reticle == null) return Rect.zero;
                _reticle.GetWorldCorners(ReticleCorners); // kanvas overlay: koordinat dunia = piksel layar
                return Rect.MinMaxRect(ReticleCorners[0].x, ReticleCorners[0].y, ReticleCorners[2].x, ReticleCorners[2].y);
            }
        }

        static readonly Vector3[] ReticleCorners = new Vector3[4];

        // Batas area kamera untuk kotak deteksi (unit kanvas dari tepi area aman): di bawah bilah atas +
        // strip sensor, di atas bilah bawah. Kotak dan labelnya tidak keluar layar atau menimpa panel.
        const float BoxTopInset = 136f, BoxBottomInset = 80f, BoxSideInset = 4f, TagHeight = 20f;

        // bilah atas
        Image _trackDot;
        TextMeshProUGUI _trackText;
        TextMeshProUGUI[] _sensorVals;
        TextMeshProUGUI _iotText;
        Image _iotDot;
        GameObject _demoChip;

        // bidik pindai
        RectTransform _reticle, _scanLine;
        RectTransform[] _corners;
        TextMeshProUGUI _hint;
        CanvasGroup _reticleGroup;

        // kotak deteksi
        RectTransform _boxLayer;
        readonly List<BoxView> _boxes = new List<BoxView>();

        // panel analisis
        CanvasGroup _panelGroup;
        Image _ring;
        TextMeshProUGUI _ringPct, _panelTitle, _panelText;
        StepView[] _steps;
        float _progress, _progressShown, _panelHoldUntil;
        string _stage = "idle";

        // notifikasi + bilah bawah
        CanvasGroup _toastGroup;
        TextMeshProUGUI _toastText;
        float _toastUntil;
        TextMeshProUGUI _countText;

        static readonly (string id, string en)[] StepNames =
        {
            ("Deteksi tanaman", "Detect plant"), ("Klasifikasi penyakit", "Classify disease"),
            ("Validasi sensor IoT", "IoT sensor check"), ("Tempel label AR", "Place AR label"),
        };

        // teks tetap yang ditulis ulang saat bahasa berganti (Loc.Changed)
        readonly List<(TextMeshProUGUI t, string id, string en)> _texts = new List<(TextMeshProUGUI, string, string)>();
        SensorMsg _lastSensor;
        int _lastCount;

        TextMeshProUGUI Tr(TextMeshProUGUI t, string id, string en)
        {
            _texts.Add((t, id, en));
            t.text = Loc.T(id, en);
            return t;
        }

        string DefaultHint => Loc.T("Arahkan kamera ke daun padi", "Point the camera at rice leaves");

        void Relabel()
        {
            if (Canvas == null) return;
            foreach (var (t, id, en) in _texts) t.text = Loc.T(id, en);
            SetSensor(_lastSensor);
            SetLabelCount(_lastCount);
            if (_stage == "idle") _hint.text = DefaultHint;
        }

        void OnDestroy() => Loc.Changed -= Relabel;

        class BoxView
        {
            public RectTransform root;
            public Image fill;
            public Image[] bars;
            public Image tag;
            public TextMeshProUGUI tagText;
        }

        class StepView
        {
            public Image dot, halo;
            public TextMeshProUGUI text;
        }

        // ------------------------------------------------------------------ pembuatan

        public void Build(bool demo)
        {
            var go = new GameObject("ScanHUD", typeof(RectTransform));
            go.layer = 5;
            go.transform.SetParent(transform, false);
            Canvas = go.AddComponent<Canvas>();
            Canvas.renderMode = RenderMode.ScreenSpaceOverlay;
            Canvas.sortingOrder = 10;
            var scaler = go.AddComponent<CanvasScaler>();
            scaler.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            scaler.referenceResolution = new Vector2(390, 844);
            scaler.matchWidthOrHeight = 0f;
            go.AddComponent<GraphicRaycaster>();
            var canvasRect = (RectTransform)go.transform;

            // gradasi gelap atas/bawah agar teks terbaca di atas gambar kamera
            var top = Ui.Image(canvasRect, "TopScrim", Sprites.VFade, new Color(0, 0, 0, 0.62f));
            top.rectTransform.anchorMin = new Vector2(0, 1);
            top.rectTransform.anchorMax = new Vector2(1, 1);
            top.rectTransform.pivot = new Vector2(0.5f, 1);
            top.rectTransform.sizeDelta = new Vector2(0, 230);
            var bottom = Ui.Image(canvasRect, "BottomScrim", Sprites.VFade, new Color(0, 0, 0, 0.7f));
            bottom.rectTransform.anchorMin = Vector2.zero;
            bottom.rectTransform.anchorMax = new Vector2(1, 0);
            bottom.rectTransform.pivot = new Vector2(0.5f, 0.5f);
            bottom.rectTransform.sizeDelta = new Vector2(0, 330);
            bottom.rectTransform.anchoredPosition = new Vector2(0, 165);
            bottom.rectTransform.localScale = new Vector3(1, -1, 1); // dibalik: buram di bawah

            _boxLayer = Ui.Node("Boxes", canvasRect).Fill();
            BuildReticle(canvasRect);

            Root = Ui.Node("SafeArea", canvasRect).Fill();
            BuildTopBar();
            BuildSensorStrip();
            BuildPanel();
            BuildToast();
            BuildBottomBar();

            _demoChip = Ui.Panel(Root, "DemoChip", new Color(1f, 0.85f, 0.2f, 0.95f), 10).gameObject;
            ((RectTransform)_demoChip.transform).Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -140), new Vector2(150, 22));
            var demoText = Tr(Ui.Text(_demoChip.transform, "Text", "", 10, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center),
                "MODE DEMO · tanpa Flutter", "DEMO MODE · no Flutter");
            demoText.rectTransform.Fill();
            _demoChip.SetActive(demo);

            SetTracking(false, Loc.T("Menyiapkan AR…", "Preparing AR…"));
            SetSensor(null);
            SetLabelCount(0);
            Loc.Changed -= Relabel;
            Loc.Changed += Relabel;
            _panelGroup.alpha = 0;
            _toastGroup.alpha = 0;
        }

        void BuildTopBar()
        {
            var bar = Ui.Node("TopBar", Root).Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -8), new Vector2(358, 48));

            var back = Ui.Image(bar, "Back", Sprites.Circle, Theme.Glass);
            back.raycastTarget = true;
            back.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), Vector2.zero, new Vector2(44, 44));
            back.gameObject.AddComponent<Button>().onClick.AddListener(() => BackPressed?.Invoke());
            var ring = Ui.Image(back.transform, "Line", Sprites.RingThin, Theme.GlassLine);
            ring.rectTransform.Fill();
            Ui.Chevron(back.transform, 22, Color.white).Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(-2, 0), new Vector2(22, 22));

            var title = Ui.Text(bar, "Title", "Scan AR", 21, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            title.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0), new Vector2(56, -2), new Vector2(170, 28));
            var sub = Ui.Text(bar, "Subtitle", "AgroLens · Plant Health AI", 11, Theme.Muted, FontStyles.Normal, TextAlignmentOptions.Left);
            sub.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 1), new Vector2(56, -2), new Vector2(190, 16));

            var chip = Ui.Panel(bar, "Tracking", Theme.Glass, 15);
            chip.rectTransform.Place(new Vector2(1, 0.5f), new Vector2(1, 0.5f), Vector2.zero, new Vector2(122, 30));
            _trackDot = Ui.Image(chip.transform, "Dot", Sprites.Circle, Theme.Lime);
            _trackDot.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), new Vector2(12, 0), new Vector2(8, 8));
            _trackText = Ui.Text(chip.transform, "Text", "", 11, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _trackText.rectTransform.Fill(26, 0, 8, 0);
            _trackText.enableWordWrapping = false;
        }

        void BuildSensorStrip()
        {
            var strip = Ui.Panel(Root, "SensorStrip", Theme.Glass, 16);
            strip.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -66), new Vector2(358, 62));

            _iotDot = Ui.Image(strip.transform, "IotDot", Sprites.Circle, Theme.Lime);
            _iotDot.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 0.5f), new Vector2(14, -15), new Vector2(7, 7));
            _iotText = Ui.Text(strip.transform, "IotText", "SENSOR IoT", 9.5f, Theme.Muted, FontStyles.Bold, TextAlignmentOptions.Left);
            _iotText.characterSpacing = 6;
            _iotText.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 0.5f), new Vector2(26, -15), new Vector2(300, 14));

            (string id, string en)[] names = { ("Suhu", "Temp"), ("Udara", "Air"), ("Tanah", "Soil"), ("pH", "pH") };
            _sensorVals = new TextMeshProUGUI[4];
            for (var i = 0; i < 4; i++)
            {
                var cell = Ui.Node("Cell" + i, strip.transform);
                cell.anchorMin = new Vector2(i / 4f, 0);
                cell.anchorMax = new Vector2((i + 1) / 4f, 0);
                cell.pivot = new Vector2(0.5f, 0);
                cell.sizeDelta = new Vector2(0, 40);
                cell.anchoredPosition = new Vector2(0, 4);
                var v = Ui.Text(cell, "Value", "–", 16, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
                v.rectTransform.Fill(14, 0, 2, 16);
                v.enableWordWrapping = false;
                var n = Tr(Ui.Text(cell, "Name", "", 10, Theme.Muted, FontStyles.Normal, TextAlignmentOptions.Left), names[i].id, names[i].en);
                n.rectTransform.Fill(14, 22, 2, 2);
                _sensorVals[i] = v;
                if (i > 0)
                {
                    var sep = Ui.Image(cell, "Sep", null, Theme.GlassLine);
                    sep.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(0, 0), new Vector2(1, 26));
                }
            }
        }

        void BuildReticle(RectTransform parent)
        {
            _reticle = Ui.Node("Reticle", parent).Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(0, 30), new Vector2(240, 240));
            _reticleGroup = _reticle.gameObject.AddComponent<CanvasGroup>();
            _reticleGroup.interactable = false;
            _reticleGroup.blocksRaycasts = false;

            var glow = Ui.Image(_reticle, "Glow", Sprites.Glow, new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, 0.10f));
            glow.rectTransform.Fill(-40, -40, -40, -40);

            _corners = new RectTransform[4];
            for (var i = 0; i < 4; i++)
            {
                var c = Ui.Node("Corner" + i, _reticle);
                var ax = i % 2 == 0 ? 0f : 1f;
                var ay = i < 2 ? 1f : 0f;
                c.Place(new Vector2(ax, ay), new Vector2(ax, ay), Vector2.zero, new Vector2(46, 46));
                var h = Ui.Panel(c, "H", Color.white, 2.5f);
                h.rectTransform.Place(new Vector2(ax, ay), new Vector2(ax, ay), Vector2.zero, new Vector2(46, 5));
                var v = Ui.Panel(c, "V", Color.white, 2.5f);
                v.rectTransform.Place(new Vector2(ax, ay), new Vector2(ax, ay), Vector2.zero, new Vector2(5, 46));
                _corners[i] = c;
            }

            _scanLine = Ui.Image(_reticle, "ScanLine", Sprites.HGlow, Theme.Lime).rectTransform;
            _scanLine.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(250, 34));
            var core = Ui.Image(_scanLine, "Core", Sprites.Rounded, new Color(0.9f, 1f, 0.75f, 0.95f), 1);
            core.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(200, 2));

            var dot = Ui.Image(_reticle, "Center", Sprites.Circle, new Color(1, 1, 1, 0.9f));
            dot.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(6, 6));

            _hint = Ui.Text(_reticle, "Hint", DefaultHint, 13, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            _hint.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 1), new Vector2(0, -16), new Vector2(320, 22));
        }

        void BuildPanel()
        {
            var panel = Ui.Panel(Root, "AnalysisPanel", Theme.Glass, 22);
            panel.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, 98), new Vector2(358, 124));
            _panelGroup = panel.gameObject.AddComponent<CanvasGroup>();
            _panelGroup.blocksRaycasts = false;

            var track = Ui.Image(panel.transform, "RingTrack", Sprites.Ring, new Color(1, 1, 1, 0.14f));
            track.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(16, -14), new Vector2(58, 58));
            _ring = Ui.Image(track.transform, "Ring", Sprites.Ring, Theme.Lime);
            _ring.rectTransform.Fill();
            _ring.type = Image.Type.Filled;
            _ring.fillMethod = Image.FillMethod.Radial360;
            _ring.fillOrigin = (int)Image.Origin360.Top;
            _ring.fillClockwise = true;
            _ring.fillAmount = 0;
            _ringPct = Ui.Text(track.transform, "Pct", "0%", 14, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            _ringPct.rectTransform.Fill();

            _panelTitle = Ui.Text(panel.transform, "Title", "MENGANALISIS", 10.5f, Theme.Lime, FontStyles.Bold, TextAlignmentOptions.Left);
            _panelTitle.characterSpacing = 8;
            _panelTitle.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(88, -18), new Vector2(250, 16));
            _panelText = Ui.Text(panel.transform, "Text", "", 16, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _panelText.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(88, -36), new Vector2(256, 40));

            _steps = new StepView[StepNames.Length];
            for (var i = 0; i < StepNames.Length; i++)
            {
                var cell = Ui.Node("Step" + i, panel.transform);
                cell.anchorMin = new Vector2(i / 4f, 0);
                cell.anchorMax = new Vector2((i + 1) / 4f, 0);
                cell.pivot = new Vector2(0.5f, 0);
                cell.sizeDelta = new Vector2(0, 40);
                cell.anchoredPosition = new Vector2(0, 8);
                var halo = Ui.Image(cell, "Halo", Sprites.Circle, new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, 0.3f));
                halo.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -8), new Vector2(18, 18));
                var dot = Ui.Image(cell, "Dot", Sprites.Circle, Color.white);
                dot.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -8), new Vector2(9, 9));
                var t = Tr(Ui.Text(cell, "Text", "", 9.5f, Theme.Muted, FontStyles.Normal, TextAlignmentOptions.Top), StepNames[i].id, StepNames[i].en);
                t.rectTransform.Fill(2, 18, 2, 0);
                _steps[i] = new StepView { dot = dot, halo = halo, text = t };
                if (i < StepNames.Length - 1)
                {
                    var link = Ui.Image(cell, "Link", null, new Color(1, 1, 1, 0.18f));
                    link.rectTransform.Place(new Vector2(1, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -8), new Vector2(46, 1.5f));
                }
            }
        }

        void BuildToast()
        {
            var toast = Ui.Panel(Root, "Toast", new Color(0.08f, 0.12f, 0.09f, 0.88f), 16);
            toast.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, 234), new Vector2(300, 32));
            _toastGroup = toast.gameObject.AddComponent<CanvasGroup>();
            _toastGroup.blocksRaycasts = false;
            var accent = Ui.Image(toast.transform, "Accent", Sprites.Circle, Theme.Lime);
            accent.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), new Vector2(14, 0), new Vector2(8, 8));
            _toastText = Ui.Text(toast.transform, "Text", "", 12, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _toastText.rectTransform.Fill(30, 0, 12, 0);
            _toastText.enableWordWrapping = false;
        }

        void BuildBottomBar()
        {
            var bar = Ui.Node("BottomBar", Root).Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, 26), new Vector2(358, 48));
            var clear = Ui.Button(bar, "Clear", "", Theme.Glass, Color.white, 24, 13, () => ClearPressed?.Invoke());
            Tr(clear.GetComponentInChildren<TextMeshProUGUI>(), "Bersihkan", "Clear");
            ((RectTransform)clear.transform).Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), Vector2.zero, new Vector2(112, 46));
            var to2d = Ui.Button(bar, "Scan2D", "", Color.white, Theme.Ink, 24, 13, () => Scan2dPressed?.Invoke());
            Tr(to2d.GetComponentInChildren<TextMeshProUGUI>(), "Scan 2D", "2D Scan");
            ((RectTransform)to2d.transform).Place(new Vector2(1, 0.5f), new Vector2(1, 0.5f), Vector2.zero, new Vector2(112, 46));

            var count = Ui.Panel(bar, "Count", new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, 0.22f), 18);
            count.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(108, 36));
            _countText = Ui.Text(count.transform, "Text", "", 12, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            _countText.rectTransform.Fill();

            var note = Tr(Ui.Text(Root, "Disclaimer", "", 9.5f, new Color(1, 1, 1, 0.55f), FontStyles.Normal, TextAlignmentOptions.Center),
                "AR hanya visualisasi · diagnosis dari Computer Vision", "AR is visualization only · diagnosis from Computer Vision");
            note.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, 6), new Vector2(358, 14));
        }

        // ------------------------------------------------------------------ API

        /// <summary>
        /// Gambar latar pengganti kamera (mode demo di Editor / pratinjau). Diletakkan pada kanvas terpisah
        /// jauh di belakang, sehingga label 3D tetap tampil di depannya.
        /// </summary>
        public void SetBackdrop(Texture tex, Camera cam)
        {
            if (tex == null || cam == null) return;
            var go = new GameObject("DemoBackdrop", typeof(RectTransform));
            go.transform.SetParent(transform, false);
            var c = go.AddComponent<Canvas>();
            c.renderMode = RenderMode.ScreenSpaceCamera;
            c.worldCamera = cam;
            c.planeDistance = Mathf.Min(20f, cam.farClipPlane * 0.8f);
            c.sortingOrder = -100;
            var img = Ui.Node("Image", go.transform).gameObject.AddComponent<RawImage>();
            img.texture = tex;
            img.raycastTarget = false;
            var fit = img.gameObject.AddComponent<AspectRatioFitter>();
            fit.aspectMode = AspectRatioFitter.AspectMode.EnvelopeParent; // memenuhi layar seperti kamera
            fit.aspectRatio = tex.width / (float)tex.height;
        }

        public void SetTracking(bool ok, string text)
        {
            _trackDot.color = ok ? Theme.Lime : Theme.Hex("#FFB74D");
            _trackText.text = text;
        }

        public void SetSensor(SensorMsg s)
        {
            _lastSensor = s;
            string F(float v, string unit, int d = 1) => SensorMsg.Has(v) ? Theme.Num(v, d) + unit : "–";
            _sensorVals[0].text = s == null ? "–" : F(s.temp, "°C");
            _sensorVals[1].text = s == null ? "–" : F(s.hum, "%", 0);
            _sensorVals[2].text = s == null ? "–" : F(s.soil, "%", 0);
            _sensorVals[3].text = s == null ? "–" : F(s.ph, "");
            var live = s != null && s.live;
            _iotDot.color = s == null ? new Color(1, 1, 1, 0.35f) : live ? Theme.Lime : Theme.Hex("#FFB74D");
            _iotText.text = s == null ? Loc.T("SENSOR IoT · MENUNGGU DATA", "IoT SENSOR · WAITING FOR DATA") :
                live ? Loc.T("SENSOR IoT · LIVE", "IoT SENSOR · LIVE") :
                Loc.T("SENSOR IoT · DATA TERAKHIR", "IoT SENSOR · LAST DATA") + (string.IsNullOrEmpty(s.time) ? "" : " " + s.time);
        }

        public void SetLabelCount(int n)
        {
            _lastCount = n;
            _countText.text = n == 0 ? Loc.T("Belum ada label", "No labels yet") : n + Loc.T(" label AR", n == 1 ? " AR label" : " AR labels");
        }

        public void Toast(string text, float seconds = 2.4f)
        {
            _toastText.text = text;
            _toastUntil = Time.unscaledTime + seconds;
            FitToast();
        }

        void FitToast()
        {
            var w = _toastText.GetPreferredValues(text: _toastText.text, 1000, 30).x + 46;
            ((RectTransform)_toastText.transform.parent).sizeDelta = new Vector2(Mathf.Clamp(w, 160, 358), 32);
            _toastText.enableAutoSizing = w > 358;
            _toastText.fontSizeMin = 9;
            _toastText.fontSizeMax = 12;
        }

        /// <summary>Hasil frame: kotak deteksi (sudah dalam koordinat layar, piksel) dan tahap analisis.</summary>
        public void SetFrame(FrameResultMsg r, IList<(Rect rect, BoxMsg box)> screenBoxes)
        {
            _progress = Mathf.Clamp01(r.progress);
            _stage = string.IsNullOrEmpty(r.stage) ? "idle" : r.stage;
            if (_stage != "idle") _panelHoldUntil = Time.unscaledTime + 0.8f;
            _panelText.text = !string.IsNullOrEmpty(r.hint) ? r.hint : _stage switch
            {
                "detect" => Loc.T("Mendeteksi tanaman…", "Detecting the plant…"),
                "classify" => Loc.T("Mengenali gejala penyakit…", "Recognizing disease symptoms…"),
                "validate" => Loc.T("Memastikan hasil stabil…", "Making sure the result is stable…"),
                _ => DefaultHint,
            };
            if (!string.IsNullOrEmpty(r.hint)) _hint.text = r.hint;
            UpdateBoxes(screenBoxes);
        }

        /// <summary>Hasil tervalidasi sudah ditempel: semua tahap selesai, panel memudar sebentar lagi.</summary>
        public void MarkPlaced(string text)
        {
            _stage = "placed";
            _progress = 1;
            _panelText.text = text;
            _panelHoldUntil = Time.unscaledTime + 1.6f;
            UpdateBoxes(Array.Empty<(Rect, BoxMsg)>());
        }

        public void ResetAnalysis()
        {
            _stage = "idle";
            _progress = 0;
            UpdateBoxes(Array.Empty<(Rect, BoxMsg)>());
        }

        void UpdateBoxes(IList<(Rect rect, BoxMsg box)> list)
        {
            var scale = Canvas.scaleFactor <= 0 ? 1f : Canvas.scaleFactor; // piksel layar -> unit kanvas
            var safe = Screen.safeArea;
            float left = safe.xMin / scale + BoxSideInset, right = safe.xMax / scale - BoxSideInset;
            float bottom = safe.yMin / scale + BoxBottomInset, top = safe.yMax / scale - BoxTopInset;
            while (_boxes.Count < list.Count) _boxes.Add(MakeBox());
            for (var i = 0; i < _boxes.Count; i++)
            {
                var b = _boxes[i];
                var on = i < list.Count;
                Rect r = default;
                BoxMsg box = null;
                if (on)
                {
                    var (rect, bm) = list[i];
                    box = bm;
                    // potong ke area kamera; kotak yang hampir seluruhnya di luar tidak digambar
                    r = Rect.MinMaxRect(Mathf.Max(left, rect.xMin / scale), Mathf.Max(bottom, rect.yMin / scale),
                        Mathf.Min(right, rect.xMax / scale), Mathf.Min(top, rect.yMax / scale));
                    on = r.width >= 16 && r.height >= 16;
                }
                b.root.gameObject.SetActive(on);
                if (!on) continue;
                var c = Theme.ForLabel(box.label);
                b.root.anchoredPosition = r.min;
                b.root.sizeDelta = new Vector2(Mathf.Max(24, r.width), Mathf.Max(24, r.height));
                b.fill.color = new Color(c.r, c.g, c.b, 0.10f);
                foreach (var bar in b.bars) bar.color = c;
                b.tag.color = c;
                b.tagText.color = Theme.OnColor(c);
                b.tagText.text = $"{Theme.NameOf(box.label)}  {Mathf.RoundToInt(box.conf * 100)}%";
                var tw = Mathf.Min(b.tagText.GetPreferredValues(b.tagText.text, 400, TagHeight).x + 18, right - left);
                var tr = b.tag.rectTransform;
                tr.sizeDelta = new Vector2(tw, TagHeight);
                // label di atas kotak; bila tidak muat (kotak menempel batas atas) di dalam kotak.
                // Digeser ke kiri bila melewati tepi kanan layar.
                var dx = Mathf.Min(0, right - (r.xMin + tw));
                var inside = r.yMax + 4 + TagHeight > top;
                tr.pivot = inside ? new Vector2(0, 1) : Vector2.zero;
                tr.anchoredPosition = inside ? new Vector2(dx + 4, -4) : new Vector2(dx, 4);
            }
        }

        BoxView MakeBox()
        {
            var root = Ui.Node("Box", _boxLayer);
            root.anchorMin = root.anchorMax = Vector2.zero;
            root.pivot = Vector2.zero;
            var fill = Ui.Panel(root, "Fill", Color.clear, 10);
            fill.rectTransform.Fill();
            var bars = new Image[8];
            for (var i = 0; i < 4; i++)
            {
                var ax = i % 2 == 0 ? 0f : 1f;
                var ay = i < 2 ? 1f : 0f;
                var h = Ui.Panel(root, "H" + i, Color.white, 1.5f);
                h.rectTransform.Place(new Vector2(ax, ay), new Vector2(ax, ay), Vector2.zero, new Vector2(22, 3.5f));
                var v = Ui.Panel(root, "V" + i, Color.white, 1.5f);
                v.rectTransform.Place(new Vector2(ax, ay), new Vector2(ax, ay), Vector2.zero, new Vector2(3.5f, 22));
                bars[i * 2] = h;
                bars[i * 2 + 1] = v;
            }
            var tag = Ui.Panel(root, "Tag", Color.white, 10);
            tag.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 0), new Vector2(0, 4), new Vector2(90, 20));
            var t = Ui.Text(tag.transform, "Text", "", 11, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            t.rectTransform.Fill();
            t.enableWordWrapping = false;
            return new BoxView { root = root, fill = fill, bars = bars, tag = tag, tagText = t };
        }

        // ------------------------------------------------------------------ animasi

        Rect _safe;

        void Update()
        {
            ApplySafeArea();
            Animate(Time.unscaledTime, Time.unscaledDeltaTime);
        }

        /// <summary>Bilah atas/bawah tidak tertutup poni (notch) atau bilah navigasi HP.</summary>
        void ApplySafeArea()
        {
            var s = Screen.safeArea;
            if (s == _safe || Screen.width <= 0 || Screen.height <= 0) return;
            _safe = s;
            Root.anchorMin = new Vector2(s.xMin / Screen.width, s.yMin / Screen.height);
            Root.anchorMax = new Vector2(s.xMax / Screen.width, s.yMax / Screen.height);
            Root.offsetMin = Root.offsetMax = Vector2.zero;
        }

        /// <summary>Animasi HUD; dipanggil juga oleh pratinjau editor dengan waktu tetap.</summary>
        public void Animate(float now, float dt)
        {
            if (Canvas == null) return;
            var hasBoxes = false;
            foreach (var b in _boxes) hasBoxes |= b.root.gameObject.activeSelf;

            // bidik: sudut "bernapas", garis pindai naik-turun; memudar saat kotak deteksi tampil
            _reticleGroup.alpha = Mathf.MoveTowards(_reticleGroup.alpha, hasBoxes || LabelOverReticle || _stage == "placed" ? 0f : 1f, dt * 4f);
            var breathe = 1f + Mathf.Sin(now * 2.4f) * 0.035f;
            _reticle.localScale = new Vector3(breathe, breathe, 1);
            var phase = Mathf.PingPong(now * 0.55f, 1f);
            var eased = Mathf.SmoothStep(0, 1, phase);
            _scanLine.anchoredPosition = new Vector2(0, -eased * _reticle.sizeDelta.y);
            var lineAlpha = 0.55f + 0.45f * Mathf.Sin(eased * Mathf.PI);
            var lc = Theme.Lime;
            _scanLine.GetComponent<Image>().color = new Color(lc.r, lc.g, lc.b, lineAlpha);

            // panel analisis
            var showPanel = _stage != "idle" || now < _panelHoldUntil;
            _panelGroup.alpha = Mathf.MoveTowards(_panelGroup.alpha, showPanel ? 1f : 0f, dt * 5f);
            _progressShown = Mathf.MoveTowards(_progressShown, _progress, dt * 1.6f);
            _ring.fillAmount = _progressShown;
            _ringPct.text = Mathf.RoundToInt(_progressShown * 100) + "%";
            _panelTitle.text = _stage == "placed" ? Loc.T("HASIL TERVALIDASI", "VALIDATED RESULT") : Loc.T("MENGANALISIS", "ANALYZING");
            var active = _stage switch { "detect" => 0, "classify" => 1, "validate" => 2, "placed" => 4, _ => -1 };
            for (var i = 0; i < _steps.Length; i++)
            {
                var s = _steps[i];
                var done = i < active;
                var isActive = i == active;
                s.dot.color = done ? Theme.Lime : isActive ? Color.white : new Color(1, 1, 1, 0.3f);
                s.text.color = done || isActive ? Color.white : new Color(1, 1, 1, 0.5f);
                var pulse = isActive ? 1f + 0.5f * Mathf.PingPong(now * 2f, 1f) : (done ? 1f : 0f);
                s.halo.rectTransform.localScale = Vector3.one * pulse;
                s.halo.color = new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, isActive ? 0.45f * (2f - pulse) : done ? 0.25f : 0f);
            }

            // notifikasi
            _toastGroup.alpha = Mathf.MoveTowards(_toastGroup.alpha, now < _toastUntil ? 1f : 0f, dt * 5f);

            // titik status AR berkedip pelan
            var td = _trackDot.color;
            _trackDot.color = new Color(td.r, td.g, td.b, 0.55f + 0.45f * Mathf.Abs(Mathf.Sin(now * 2f)));
        }

        /// <summary>Untuk pratinjau: atur keadaan panel langsung tanpa animasi.</summary>
        public void ForceState(float progress, string stage, string text)
        {
            _progress = _progressShown = progress;
            _stage = stage;
            _panelText.text = text;
            _panelGroup.alpha = 1;
            Animate(1.2f, 0);
            _panelGroup.alpha = 1;
        }

        public void ForceToast(string text)
        {
            _toastText.text = text;
            _toastGroup.alpha = 1;
            _toastUntil = float.MaxValue;
            FitToast();
        }
    }
}
