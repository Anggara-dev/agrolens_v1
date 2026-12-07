// HUD layar Scan AR: bilah atas, data sensor IoT, bidik pindai beranimasi, kotak deteksi, panel analisis
// (cincin progres + tahapan), kartu hasil, notifikasi singkat, dan dok bawah (Bersihkan · tombol pindai · Panduan).
// Titik fitur ARCore digambar sebagai titik berkilau (PointSparkles); kotak deteksi bergerak halus dan "mengunci"
// saat pertama muncul.
// Semua dibangun lewat kode, tanpa file gambar.
//
// Ringan di HP: elemen yang beranimasi tiap frame (bidik, panel analisis, tombol pindai, titik status) dan
// kartu hasil yang bergeser berada di kanvas anak masing-masing, jadi kanvas utama (teks sensor, bilah atas)
// tidak dibangun ulang tiap frame. Kanvas yang tidak tampak dimatikan dan animasinya dilewati.
using System;
using System.Collections.Generic;
using TMPro;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    public class ScanHud : MonoBehaviour
    {
        public event Action BackPressed, ClearPressed, HelpPressed, PausePressed;

        /// <summary>Tombol "Lihat detail" pada kartu hasil.</summary>
        public event Action<ResultMsg> DetailPressed;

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
        // strip sensor, di atas dok bawah. Kotak dan labelnya tidak keluar layar atau menimpa panel.
        const float BoxTopInset = 136f, BoxBottomInset = 112f, BoxSideInset = 4f, TagHeight = 20f;
        const float DockY = 18f, CardY = 112f;

        // bilah atas
        Image _trackDot;
        TextMeshProUGUI _trackText;

        // diagnostik AR (status AR diketuk 5 kali): titik fitur, bidang, cara label ditempel
        GameObject _debugPanel;
        TextMeshProUGUI _debugText;
        int _debugTaps;
        float _debugTapAt;

        /// <summary>Status AR diketuk 5 kali berturut-turut: diagnostik dinyalakan/dimatikan.</summary>
        public event Action DebugToggled;
        TextMeshProUGUI[] _sensorVals;
        TextMeshProUGUI _iotText;
        Image _iotDot;
        GameObject _demoChip;

        // bidik pindai
        RectTransform _reticle, _scanLine;
        Image _scanLineImg;
        TextMeshProUGUI _hint;
        RectTransform _hintBg;
        CanvasGroup _reticleGroup;
        Canvas _reticleCanvas;

        // kotak deteksi
        RectTransform _boxLayer;
        readonly List<BoxView> _boxes = new List<BoxView>();
        bool _hasBoxes;
        float _boxLeft, _boxRight, _boxBottom, _boxTop;

        /// <summary>Untuk pratinjau editor: area aman layar pratinjau (Screen.safeArea di batchmode tidak sesuai).</summary>
        public static Rect? SafeAreaOverride;

        // titik fitur ARCore
        PointSparkles _sparkles;
        Canvas _sparkleCanvas;

        // panel analisis
        CanvasGroup _panelGroup;
        Canvas _panelCanvas;
        Image _ring;
        TextMeshProUGUI _ringPct, _panelTitle, _panelText;
        StepView[] _steps;
        float _progress, _progressShown, _panelHoldUntil;
        int _pctShown = -1;
        string _stage = "idle", _titleStage;

        // kartu hasil
        CanvasGroup _cardGroup;
        Canvas _cardCanvas;
        RectTransform _card;
        Image _cardRing, _cardAccent, _termChip, _riskDot;
        TextMeshProUGUI _cardPct, _cardCap, _cardTitle, _termText, _riskText, _cardAdvice;
        GameObject _riskPill;
        ResultMsg _cardResult;
        float _cardT, _cardShownAt;
        bool _cardOpen;

        // dok bawah
        Image _shutterArc, _shutterCore;
        RectTransform _shutterCoreRect;
        GameObject _pauseIcon, _playIcon;
        GameObject _countBadge;
        TextMeshProUGUI _countText;
        bool _paused, _pausedAfterResult;

        // notifikasi
        CanvasGroup _toastGroup;
        TextMeshProUGUI _toastText;
        float _toastUntil;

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
        string PausedHint => _pausedAfterResult
            ? Loc.T("Identifikasi selesai · ketuk tombol tengah untuk scan lagi", "Identification done · tap the center button to scan again")
            : Loc.T("Analisis dijeda · ketuk tombol tengah", "Analysis paused · tap the center button");

        void Relabel()
        {
            if (Canvas == null) return;
            foreach (var (t, id, en) in _texts) t.text = Loc.T(id, en);
            SetSensor(_lastSensor);
            SetLabelCount(_lastCount);
            _titleStage = null;
            if (_paused) SetHint(PausedHint);
            else if (_stage == "idle") SetHint(DefaultHint);
            if (_cardResult != null) FillCard(_cardResult);
        }

        void OnDestroy() => Loc.Changed -= Relabel;

        class BoxView
        {
            public RectTransform root;
            public Image fill;
            public Image[] bars;
            public Image tag;
            public TextMeshProUGUI tagText;
            public Rect cur, target; // posisi tampil (dihaluskan) dan tujuan dari hasil frame terakhir (unit kanvas)
            public string label;
            public float born, tagWidth;
            public bool live, matched;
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
            var bottom = Ui.Image(canvasRect, "BottomScrim", Sprites.VFade, new Color(0, 0, 0, 0.72f));
            bottom.rectTransform.anchorMin = Vector2.zero;
            bottom.rectTransform.anchorMax = new Vector2(1, 0);
            bottom.rectTransform.pivot = new Vector2(0.5f, 0.5f);
            bottom.rectTransform.sizeDelta = new Vector2(0, 300);
            bottom.rectTransform.anchoredPosition = new Vector2(0, 150);
            bottom.rectTransform.localScale = new Vector3(1, -1, 1); // dibalik: buram di bawah

            var sparkleHost = Ui.Node("Sparkles", canvasRect).Fill();
            _sparkleCanvas = Ui.SubCanvas(sparkleHost.gameObject); // titik bergerak tiap frame
            var sparkles = Ui.Node("Points", sparkleHost).Fill();
            sparkles.pivot = Vector2.zero; // titik dalam unit kanvas dari kiri bawah layar
            sparkles.gameObject.AddComponent<CanvasRenderer>(); // dipasang eksplisit: Graphic buatan sendiri
            _sparkles = sparkles.gameObject.AddComponent<PointSparkles>();
            _sparkles.raycastTarget = false;
            _sparkles.color = new Color(0.86f, 1f, 0.5f, 0.95f);
            _sparkleCanvas.enabled = false;

            _boxLayer = Ui.Node("Boxes", canvasRect).Fill();
            Ui.SubCanvas(_boxLayer.gameObject); // kotak bergerak tiap frame hasil
            BuildReticle(canvasRect);

            Root = Ui.Node("SafeArea", canvasRect).Fill();
            BuildTopBar();
            BuildSensorStrip();
            BuildPanel();
            BuildResultCard();
            BuildToast();
            BuildDock();

            _demoChip = Ui.Panel(Root, "DemoChip", new Color(1f, 0.85f, 0.2f, 0.95f), 10).gameObject;
            ((RectTransform)_demoChip.transform).Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -176), new Vector2(150, 22));
            var demoText = Tr(Ui.Text(_demoChip.transform, "Text", "", 10, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center),
                "MODE DEMO · tanpa Flutter", "DEMO MODE · no Flutter");
            demoText.rectTransform.Fill();
            _demoChip.SetActive(demo);

            _debugPanel = Ui.Panel(Root, "Debug", new Color(0, 0, 0, 0.75f), 8).gameObject;
            ((RectTransform)_debugPanel.transform).Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -132), new Vector2(358, 74));
            _debugText = Ui.Text(_debugPanel.transform, "Text", "", 8.5f, Theme.Lime, FontStyles.Normal, TextAlignmentOptions.TopLeft);
            _debugText.rectTransform.Fill(8, 4, 8, 4);
            _debugText.enableWordWrapping = true;
            _debugText.overflowMode = TextOverflowModes.Overflow;
            _debugPanel.SetActive(false);

            SetTracking(false, Loc.T("Menyiapkan AR…", "Preparing AR…"));
            SetSensor(null);
            SetLabelCount(0);
            SetPaused(false);
            Loc.Changed -= Relabel;
            Loc.Changed += Relabel;
            _panelGroup.alpha = 0;
            _panelCanvas.enabled = false;
            _toastGroup.alpha = 0;
            _cardGroup.alpha = 0;
            _cardCanvas.enabled = false;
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
            title.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0), new Vector2(56, -2), new Vector2(130, 28));
            var sub = Ui.Text(bar, "Subtitle", "AgroLens · Plant Health AI", 11, Theme.Muted, FontStyles.Normal, TextAlignmentOptions.Left);
            sub.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 1), new Vector2(56, -2), new Vector2(160, 16));

            var chip = Ui.Panel(bar, "Tracking", Theme.Glass, 15);
            chip.rectTransform.Place(new Vector2(1, 0.5f), new Vector2(1, 0.5f), Vector2.zero, new Vector2(126, 30));
            var line = Ui.Panel(chip.transform, "Line", Theme.GlassLine, 15);
            line.rectTransform.Fill();
            line.color = new Color(1, 1, 1, 0.08f);
            var dotHost = Ui.Node("DotHost", chip.transform).Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), new Vector2(9, 0), new Vector2(14, 14));
            Ui.SubCanvas(dotHost.gameObject); // titik berkedip tidak membangun ulang bilah atas
            _trackDot = Ui.Image(dotHost, "Dot", Sprites.Circle, Theme.Lime);
            _trackDot.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(8, 8));
            _trackText = Ui.Text(chip.transform, "Text", "", 11, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _trackText.rectTransform.Fill(27, 0, 8, 0);
            _trackText.enableWordWrapping = false;

            // ketuk 5 kali: diagnostik AR untuk uji di HP (log Unity tidak tampil di logcat build rilis)
            chip.raycastTarget = true;
            var tap = chip.gameObject.AddComponent<Button>();
            tap.transition = Selectable.Transition.None;
            tap.onClick.AddListener(() =>
            {
                var now = Time.unscaledTime;
                _debugTaps = now - _debugTapAt < 0.7f ? _debugTaps + 1 : 1;
                _debugTapAt = now;
                if (_debugTaps < 5) return;
                _debugTaps = 0;
                DebugToggled?.Invoke();
            });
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
            _reticleCanvas = Ui.SubCanvas(_reticle.gameObject);
            _reticleGroup = _reticle.gameObject.AddComponent<CanvasGroup>();
            _reticleGroup.interactable = false;
            _reticleGroup.blocksRaycasts = false;

            var glow = Ui.Image(_reticle, "Glow", Sprites.Glow, new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, 0.10f));
            glow.rectTransform.Fill(-40, -40, -40, -40);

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
            }

            _scanLineImg = Ui.Image(_reticle, "ScanLine", Sprites.HGlow, Theme.Lime);
            _scanLine = _scanLineImg.rectTransform;
            _scanLine.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(250, 34));
            var core = Ui.Image(_scanLine, "Core", Sprites.Rounded, new Color(0.9f, 1f, 0.75f, 0.95f), 1);
            core.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(200, 2));

            var dot = Ui.Image(_reticle, "Center", Sprites.Circle, new Color(1, 1, 1, 0.9f));
            dot.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(6, 6));

            var hintBg = Ui.Panel(_reticle, "HintBg", new Color(0, 0, 0, 0.42f), 14);
            _hintBg = hintBg.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 1), new Vector2(0, -14), new Vector2(300, 28));
            _hint = Ui.Text(hintBg.transform, "Hint", "", 12.5f, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            _hint.rectTransform.Fill(14, 0, 14, 0);
            _hint.enableWordWrapping = false; // satu baris; pil mengikuti panjang teks, teks panjang mengecil
            _hint.enableAutoSizing = true;
            _hint.fontSizeMin = 9;
            _hint.fontSizeMax = 12.5f;
            SetHint(DefaultHint);
        }

        void BuildPanel()
        {
            var panel = Ui.Panel(Root, "AnalysisPanel", Theme.Glass, 22);
            panel.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, CardY), new Vector2(358, 112));
            _panelCanvas = Ui.SubCanvas(panel.gameObject);
            _panelGroup = panel.gameObject.AddComponent<CanvasGroup>();
            _panelGroup.blocksRaycasts = false;

            var track = Ui.Image(panel.transform, "RingTrack", Sprites.Ring, new Color(1, 1, 1, 0.14f));
            track.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(16, -12), new Vector2(52, 52));
            _ring = Ui.Image(track.transform, "Ring", Sprites.Ring, Theme.Lime);
            _ring.rectTransform.Fill();
            _ring.type = Image.Type.Filled;
            _ring.fillMethod = Image.FillMethod.Radial360;
            _ring.fillOrigin = (int)Image.Origin360.Top;
            _ring.fillClockwise = true;
            _ring.fillAmount = 0;
            _ringPct = Ui.Text(track.transform, "Pct", "0%", 13, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            _ringPct.rectTransform.Fill();

            _panelTitle = Ui.Text(panel.transform, "Title", "", 10.5f, Theme.Lime, FontStyles.Bold, TextAlignmentOptions.Left);
            _panelTitle.characterSpacing = 8;
            _panelTitle.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(82, -16), new Vector2(260, 16));
            _panelText = Ui.Text(panel.transform, "Text", "", 15, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _panelText.rectTransform.Place(new Vector2(0, 1), new Vector2(0, 1), new Vector2(82, -33), new Vector2(262, 38));

            _steps = new StepView[StepNames.Length];
            for (var i = 0; i < StepNames.Length; i++)
            {
                var cell = Ui.Node("Step" + i, panel.transform);
                cell.anchorMin = new Vector2(i / 4f, 0);
                cell.anchorMax = new Vector2((i + 1) / 4f, 0);
                cell.pivot = new Vector2(0.5f, 0);
                cell.sizeDelta = new Vector2(0, 36);
                cell.anchoredPosition = new Vector2(0, 6);
                var halo = Ui.Image(cell, "Halo", Sprites.Circle, new Color(Theme.Lime.r, Theme.Lime.g, Theme.Lime.b, 0.3f));
                halo.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -7), new Vector2(18, 18));
                var dot = Ui.Image(cell, "Dot", Sprites.Circle, Color.white);
                dot.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -7), new Vector2(9, 9));
                var t = Tr(Ui.Text(cell, "Text", "", 9.5f, Theme.Muted, FontStyles.Normal, TextAlignmentOptions.Top), StepNames[i].id, StepNames[i].en);
                t.rectTransform.Fill(2, 16, 2, 0);
                _steps[i] = new StepView { dot = dot, halo = halo, text = t };
                if (i < StepNames.Length - 1)
                {
                    var link = Ui.Image(cell, "Link", null, new Color(1, 1, 1, 0.18f));
                    link.rectTransform.Place(new Vector2(1, 1), new Vector2(0.5f, 0.5f), new Vector2(0, -7), new Vector2(46, 1.5f));
                }
            }
        }

        /// <summary>Kartu hasil di bawah layar: muncul setelah label ditempel, berisi ringkasan dan tombol detail.</summary>
        void BuildResultCard()
        {
            var host = Ui.Node("ResultCard", Root).Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, CardY), new Vector2(358, 10));
            _cardCanvas = Ui.SubCanvas(host.gameObject, interactive: true);
            _cardGroup = host.gameObject.AddComponent<CanvasGroup>();
            _card = host;

            var shadow = Ui.Image(host, "Shadow", Sprites.Glow, new Color(0, 0, 0, 0.35f));
            shadow.rectTransform.Fill(-34, -26, -34, -40);
            shadow.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            var bg = Ui.Panel(host, "Bg", Theme.Paper, 24);
            bg.rectTransform.Fill();
            bg.raycastTarget = true; // ketukan di kartu tidak tembus ke label di belakangnya
            bg.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            _cardAccent = Ui.Panel(host, "Accent", Theme.Lime, 3);
            _cardAccent.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            _cardAccent.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -7), new Vector2(46, 5));

            Ui.Column(host.gameObject, 10, new RectOffset(16, 16, 18, 14));
            Ui.FitHeight(host.gameObject).horizontalFit = ContentSizeFitter.FitMode.Unconstrained;

            // baris utama: cincin keyakinan + judul + chip istilah dan risiko
            var head = Ui.Node("Head", host);
            Ui.Row(head.gameObject, 12, null, TextAnchor.MiddleLeft);
            var track = Ui.Image(head, "RingTrack", Sprites.Ring, new Color(0, 0, 0, 0.08f));
            Ui.Size(track, 58, 58);
            _cardRing = Ui.Image(track.transform, "Ring", Sprites.Ring, Theme.Lime);
            _cardRing.rectTransform.Fill();
            _cardRing.type = Image.Type.Filled;
            _cardRing.fillMethod = Image.FillMethod.Radial360;
            _cardRing.fillOrigin = (int)Image.Origin360.Top;
            _cardPct = Ui.Text(track.transform, "Pct", "", 14, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center);
            _cardPct.rectTransform.Fill();

            var col = Ui.Node("Col", head);
            Ui.Column(col.gameObject, 4);
            Ui.Size(col, flexW: 1);
            _cardCap = Ui.Text(col, "Cap", "", 9.5f, Theme.Leaf, FontStyles.Bold);
            _cardCap.characterSpacing = 6;
            _cardTitle = Ui.Text(col, "Title", "", 19, Theme.Ink, FontStyles.Bold);
            _cardTitle.lineSpacing = -8;
            var chips = Ui.Node("Chips", col);
            Ui.Row(chips.gameObject, 6);
            var (term, termBg) = Ui.Pill(chips, "Term", Theme.Lime, 10);
            _termChip = termBg;
            Ui.Row(term.gameObject, 0, new RectOffset(9, 9, 3, 3));
            _termText = Ui.Text(term, "Text", "", 11.5f, Color.white, FontStyles.Bold);
            _termText.enableWordWrapping = false;
            var (risk, _) = Ui.Pill(chips, "Risk", Theme.PaperTint, 10);
            _riskPill = risk.gameObject;
            Ui.Row(risk.gameObject, 5, new RectOffset(8, 9, 3, 3));
            _riskDot = Ui.Image(risk, "Dot", Sprites.Circle, Color.white);
            Ui.Size(_riskDot, 7, 7);
            _riskText = Ui.Text(risk, "Text", "", 11.5f, Theme.Ink, FontStyles.Bold);
            _riskText.enableWordWrapping = false;

            // saran utama (2 baris; lengkapnya di lembar detail)
            var (advice, _) = Ui.Pill(host, "Advice", Theme.PaperTint, 12); // Pill: tinggi mengikuti teks
            Ui.Column(advice.gameObject, 0, new RectOffset(11, 11, 8, 8));
            _cardAdvice = Ui.Text(advice, "Text", "", 12.5f, Theme.Ink);

            // tombol
            var buttons = Ui.Node("Buttons", host);
            Ui.Row(buttons.gameObject, 10);
            var detail = Ui.Button(buttons, "Detail", "", Theme.Leaf, Color.white, 21, 14, () =>
            {
                if (_cardResult != null) DetailPressed?.Invoke(_cardResult);
            });
            Tr(detail.GetComponentInChildren<TextMeshProUGUI>(), "Lihat Detail", "View Details");
            Ui.Size(detail, h: 42, flexW: 1);
            var again = Ui.Button(buttons, "Again", "", Theme.PaperTint, Theme.Ink, 21, 14, HideResult);
            Tr(again.GetComponentInChildren<TextMeshProUGUI>(), "Scan Lagi", "Scan Again");
            Ui.Size(again, 128, 42);
        }

        void BuildToast()
        {
            var toast = Ui.Panel(Root, "Toast", new Color(0.08f, 0.12f, 0.09f, 0.9f), 16);
            toast.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -138), new Vector2(300, 32));
            _toastGroup = toast.gameObject.AddComponent<CanvasGroup>();
            _toastGroup.blocksRaycasts = false;
            var accent = Ui.Image(toast.transform, "Accent", Sprites.Circle, Theme.Lime);
            accent.rectTransform.Place(new Vector2(0, 0.5f), new Vector2(0, 0.5f), new Vector2(14, 0), new Vector2(8, 8));
            _toastText = Ui.Text(toast.transform, "Text", "", 12, Color.white, FontStyles.Bold, TextAlignmentOptions.Left);
            _toastText.rectTransform.Fill(30, 0, 12, 0);
            _toastText.enableWordWrapping = false;
        }

        /// <summary>Dok bawah: Bersihkan (dengan jumlah label) · tombol pindai (progres, jeda/lanjut) · Panduan.</summary>
        void BuildDock()
        {
            var dock = Ui.Node("Dock", Root).Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, DockY), new Vector2(358, 80));

            // Bersihkan
            var clear = DockButton(dock, "Clear", -118, "Bersihkan", "Clear", () => ClearPressed?.Invoke());
            Ui.Cross(clear, 18, Color.white, 2.6f).Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(18, 18));
            _countBadge = Ui.Image(clear, "Count", Sprites.Circle, Theme.Lime).gameObject;
            ((RectTransform)_countBadge.transform).Place(new Vector2(1, 1), new Vector2(0.5f, 0.5f), new Vector2(-6, -6), new Vector2(20, 20));
            _countText = Ui.Text(_countBadge.transform, "N", "", 11, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center);
            _countText.rectTransform.Fill();

            // Panduan
            var help = DockButton(dock, "Help", 118, "Panduan", "Guide", () => HelpPressed?.Invoke());
            var q = Ui.Text(help, "Q", "?", 22, Color.white, FontStyles.Bold, TextAlignmentOptions.Center);
            q.rectTransform.Fill(0, 0, 0, 2);

            // tombol pindai (tengah)
            var shutter = Ui.Image(dock, "Shutter", Sprites.Circle, new Color(0, 0, 0, 0.35f));
            shutter.raycastTarget = true;
            shutter.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(0, 4), new Vector2(78, 78));
            Ui.SubCanvas(shutter.gameObject, interactive: true); // progres & denyut tidak membangun ulang dok
            var sb = shutter.gameObject.AddComponent<Button>();
            sb.transition = Selectable.Transition.None;
            sb.onClick.AddListener(() => PausePressed?.Invoke());
            var outline = Ui.Image(shutter.transform, "Outline", Sprites.Arc, new Color(1, 1, 1, 0.85f));
            outline.rectTransform.Fill();
            _shutterArc = Ui.Image(shutter.transform, "Progress", Sprites.Arc, Theme.Lime);
            _shutterArc.rectTransform.Fill();
            _shutterArc.type = Image.Type.Filled;
            _shutterArc.fillMethod = Image.FillMethod.Radial360;
            _shutterArc.fillOrigin = (int)Image.Origin360.Top;
            _shutterArc.fillAmount = 0;
            _shutterCore = Ui.Image(shutter.transform, "Core", Sprites.Circle, Theme.Lime);
            _shutterCoreRect = _shutterCore.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(58, 58));

            _pauseIcon = Ui.Node("Pause", _shutterCoreRect).Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(20, 20)).gameObject;
            for (var i = 0; i < 2; i++)
            {
                var bar = Ui.Panel(_pauseIcon.transform, "Bar" + i, Theme.Ink, 2);
                bar.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(i == 0 ? -5 : 5, 0), new Vector2(5, 20));
            }
            var play = Ui.Image(_shutterCoreRect, "Play", Sprites.Play, Theme.Ink);
            play.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(2, 0), new Vector2(26, 26));
            _playIcon = play.gameObject;

            var note = Tr(Ui.Text(Root, "Disclaimer", "", 9, new Color(1, 1, 1, 0.5f), FontStyles.Normal, TextAlignmentOptions.Center),
                "AR hanya visualisasi · diagnosis dari Computer Vision", "AR is visualization only · diagnosis from Computer Vision");
            note.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), new Vector2(0, 3), new Vector2(358, 13));
        }

        RectTransform DockButton(RectTransform dock, string name, float x, string id, string en, Action onClick)
        {
            var b = Ui.Image(dock, name, Sprites.Circle, Theme.Glass);
            b.raycastTarget = true;
            b.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(x, 10), new Vector2(50, 50));
            b.gameObject.AddComponent<Button>().onClick.AddListener(() => onClick());
            var ring = Ui.Image(b.transform, "Line", Sprites.RingThin, Theme.GlassLine);
            ring.rectTransform.Fill();
            var cap = Tr(Ui.Text(dock, name + "Cap", "", 10, Theme.Muted, FontStyles.Bold, TextAlignmentOptions.Center), id, en);
            cap.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 1), new Vector2(x, -18), new Vector2(90, 14));
            cap.enableWordWrapping = false;
            return b.rectTransform;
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
            _countBadge.SetActive(n > 0);
            _countText.text = n.ToString();
        }

        /// <summary>
        /// Analisis dijeda (tombol tengah, atau otomatis setelah hasil tervalidasi bila [afterResult]): ikon putar,
        /// kotak deteksi dihapus, bidik meredup, panel analisis disembunyikan.
        /// </summary>
        public void SetPaused(bool paused, bool afterResult = false)
        {
            _paused = paused;
            _pausedAfterResult = paused && afterResult;
            _pauseIcon.SetActive(!paused);
            _playIcon.SetActive(paused);
            _shutterCore.color = paused ? Color.white : Theme.Lime;
            SetHint(paused ? PausedHint : DefaultHint);
            if (paused) ResetAnalysis();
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
            if (_paused) return; // balasan frame yang terlambat setelah dijeda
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
            SetHint(!string.IsNullOrEmpty(r.hint) ? r.hint : DefaultHint);
            // tanaman berikutnya mulai dianalisis: kartu hasil sebelumnya diturunkan
            if (_cardOpen && (_stage == "classify" || _stage == "validate") && Time.unscaledTime - _cardShownAt > 3f) HideResult();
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

        /// <summary>Kartu hasil untuk label yang baru ditempel atau diperbarui.</summary>
        public void ShowResult(ResultMsg r, bool immediate = false)
        {
            _cardResult = r;
            FillCard(r);
            _cardOpen = true;
            _cardShownAt = Time.unscaledTime;
            _cardCanvas.enabled = true;
            if (immediate) _cardT = 1;
            ApplyCard();
        }

        public void HideResult()
        {
            _cardOpen = false;
        }

        public bool ResultOpen => _cardOpen;

        void FillCard(ResultMsg r)
        {
            var color = !string.IsNullOrEmpty(r.color) ? Theme.Hex(r.color) : Theme.ForLabel(r.label);
            var score = Mathf.Clamp01(r.score);
            _cardRing.color = color;
            _cardRing.fillAmount = score;
            _cardPct.text = Mathf.RoundToInt(score * 100) + "%";
            _cardAccent.color = color;
            _cardCap.text = Loc.T("HASIL SCAN", "SCAN RESULT") + (r.saved ? Loc.T(" · TERSIMPAN", " · SAVED") : "");
            _cardTitle.text = PlantLabel.TitleOf(r);
            _termChip.color = color;
            _termText.color = Theme.OnColor(color);
            _termText.text = Theme.TermText(r);
            var risk = Theme.RiskText(r.risk);
            _riskPill.SetActive(risk != null);
            if (risk != null)
            {
                _riskDot.color = Theme.RiskColor(r.risk);
                _riskText.text = risk;
            }
            var tip = r.advice != null && r.advice.Length > 0 ? r.advice[0] : null;
            _cardAdvice.text = tip != null ? PlantLabel.Shorten(tip, 110) : Loc.T("Tidak ada saran khusus. Lanjutkan pemantauan rutin.", "No specific advice. Continue routine monitoring.");
            LayoutRebuilder.ForceRebuildLayoutImmediate(_card);
        }

        void ApplyCard()
        {
            var e = _cardOpen ? Ui.EaseOutBack(_cardT) : _cardT * _cardT;
            _card.anchoredPosition = new Vector2(0, CardY - (1f - e) * 60f);
            _cardGroup.alpha = Mathf.Clamp01(_cardT * 1.6f);
            _cardGroup.blocksRaycasts = _cardOpen;
            _cardCanvas.enabled = _cardT > 0.001f;
        }

        /// <summary>
        /// Kotak deteksi dari hasil frame. Kotak dicocokkan dengan kotak sebelumnya (kelas sama, terdekat) lalu
        /// digeser halus ke posisi baru; kotak baru muncul sedikit lebih besar lalu "mengunci" ke tanaman.
        /// </summary>
        void UpdateBoxes(IList<(Rect rect, BoxMsg box)> list)
        {
            var scale = Canvas.scaleFactor <= 0 ? 1f : Canvas.scaleFactor; // piksel layar -> unit kanvas
            var safe = SafeAreaOverride ?? Screen.safeArea;
            _boxLeft = safe.xMin / scale + BoxSideInset;
            _boxRight = safe.xMax / scale - BoxSideInset;
            _boxBottom = safe.yMin / scale + BoxBottomInset;
            _boxTop = safe.yMax / scale - BoxTopInset;
            var now = Time.unscaledTime;
            foreach (var b in _boxes) b.matched = false;
            for (var i = 0; i < list.Count; i++)
            {
                var (rect, box) = list[i];
                // potong ke area kamera; kotak yang hampir seluruhnya di luar tidak digambar
                var r = Rect.MinMaxRect(Mathf.Max(_boxLeft, rect.xMin / scale), Mathf.Max(_boxBottom, rect.yMin / scale),
                    Mathf.Min(_boxRight, rect.xMax / scale), Mathf.Min(_boxTop, rect.yMax / scale));
                if (r.width < 16 || r.height < 16) continue;

                BoxView view = null;
                var bestD = 140f;
                foreach (var b in _boxes)
                {
                    if (!b.live || b.matched || b.label != box.label) continue;
                    var d = Vector2.Distance(b.target.center, r.center);
                    if (d < bestD)
                    {
                        bestD = d;
                        view = b;
                    }
                }
                if (view == null)
                {
                    foreach (var b in _boxes)
                    {
                        if (b.live || b.matched) continue;
                        view = b;
                        break;
                    }
                    if (view == null)
                    {
                        view = MakeBox();
                        _boxes.Add(view);
                    }
                    var grow = new Vector2(r.width, r.height) * 0.12f; // muncul lebih besar lalu mengunci
                    view.cur = Application.isPlaying ? Rect.MinMaxRect(r.xMin - grow.x, r.yMin - grow.y, r.xMax + grow.x, r.yMax + grow.y) : r;
                    view.born = now;
                    view.live = true;
                    view.root.gameObject.SetActive(true);
                }
                view.matched = true;
                view.target = r;
                if (view.label != box.label)
                {
                    view.label = box.label;
                    var c = Theme.ForLabel(box.label);
                    foreach (var bar in view.bars) bar.color = c;
                    view.tag.color = c;
                    view.tagText.color = Theme.OnColor(c);
                }
                var text = $"{Theme.NameOf(box.label)}  {Mathf.RoundToInt(box.conf * 100)}%";
                if (view.tagText.text != text)
                {
                    view.tagText.text = text;
                    view.tagWidth = view.tagText.GetPreferredValues(text, 400, TagHeight).x + 18;
                }
                LayoutBox(view, now);
            }
            _hasBoxes = false;
            foreach (var b in _boxes)
            {
                if (b.live && !b.matched)
                {
                    b.live = false;
                    b.root.gameObject.SetActive(false);
                }
                _hasBoxes |= b.live;
            }
        }

        /// <summary>Kotak tampil dihaluskan menuju posisi tujuan; berhenti dihitung bila sudah diam.</summary>
        void AnimateBoxes(float now, float dt)
        {
            if (!_hasBoxes) return;
            var k = 1f - Mathf.Exp(-12f * dt);
            foreach (var b in _boxes)
            {
                if (!b.live) continue;
                var settled = now - b.born > 0.45f &&
                              Mathf.Abs(b.cur.xMin - b.target.xMin) < 0.3f && Mathf.Abs(b.cur.yMin - b.target.yMin) < 0.3f &&
                              Mathf.Abs(b.cur.width - b.target.width) < 0.3f && Mathf.Abs(b.cur.height - b.target.height) < 0.3f;
                if (settled) continue;
                b.cur = Rect.MinMaxRect(Mathf.Lerp(b.cur.xMin, b.target.xMin, k), Mathf.Lerp(b.cur.yMin, b.target.yMin, k),
                    Mathf.Lerp(b.cur.xMax, b.target.xMax, k), Mathf.Lerp(b.cur.yMax, b.target.yMax, k));
                LayoutBox(b, now);
            }
        }

        void LayoutBox(BoxView b, float now)
        {
            var r = b.cur;
            b.root.anchoredPosition = r.min;
            b.root.sizeDelta = new Vector2(Mathf.Max(24, r.width), Mathf.Max(24, r.height));
            // mengunci: siku memendek dari 34 ke 22 dan isi kotak berkilat lalu meredup
            var lockT = Application.isPlaying ? Ui.EaseOutCubic(Mathf.Clamp01((now - b.born) / 0.4f)) : 1f;
            var len = Mathf.Lerp(34f, 22f, lockT);
            var thick = Mathf.Lerp(5f, 3.5f, lockT);
            for (var i = 0; i < 4; i++)
            {
                b.bars[i * 2].rectTransform.sizeDelta = new Vector2(len, thick);
                b.bars[i * 2 + 1].rectTransform.sizeDelta = new Vector2(thick, len);
            }
            var c = b.tag.color;
            b.fill.color = new Color(c.r, c.g, c.b, Mathf.Lerp(0.28f, 0.10f, lockT));

            var tw = Mathf.Min(b.tagWidth, _boxRight - _boxLeft);
            var tr = b.tag.rectTransform;
            tr.sizeDelta = new Vector2(tw, TagHeight);
            // label di atas kotak; bila tidak muat (kotak menempel batas atas) di dalam kotak.
            // Digeser ke kiri bila melewati tepi kanan layar.
            var dx = Mathf.Min(0, _boxRight - (r.xMin + tw));
            var inside = r.yMax + 4 + TagHeight > _boxTop;
            tr.pivot = inside ? new Vector2(0, 1) : Vector2.zero;
            tr.anchoredPosition = inside ? new Vector2(dx + 4, -4) : new Vector2(dx, 4);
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
            root.gameObject.SetActive(false);
            return new BoxView { root = root, fill = fill, bars = bars, tag = tag, tagText = t };
        }

        /// <summary>Petunjuk di bawah bidik: satu baris, pil mengikuti panjang teks.</summary>
        void SetHint(string text)
        {
            if (_hint == null || _hint.text == text) return;
            _hint.text = text;
            var w = _hint.GetPreferredValues(text, 1000, 28).x + 28;
            _hintBg.sizeDelta = new Vector2(Mathf.Clamp(w, 150, 330), 28);
        }

        /// <summary>Teks diagnostik AR; null = disembunyikan.</summary>
        public void SetDebug(string text)
        {
            var on = text != null;
            if (_debugPanel.activeSelf != on) _debugPanel.SetActive(on);
            if (on && _debugText.text != text) _debugText.text = text;
        }

        /// <summary>Lapisan titik fitur ARCore (diisi ScanController).</summary>
        public PointSparkles Sparkles => _sparkles;

        /// <summary>Kanvas titik fitur dimatikan saat tidak dipakai (dijeda, detail atau panduan terbuka).</summary>
        public void SetSparklesVisible(bool on)
        {
            if (_sparkleCanvas.enabled != on) _sparkleCanvas.enabled = on;
        }

        public bool Paused => _paused;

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

            // bidik: sudut "bernapas", garis pindai naik-turun; memudar saat kotak deteksi / label / kartu tampil
            var reticleTarget = _hasBoxes || LabelOverReticle || _stage == "placed" ? 0f : _paused ? 0.45f : 1f;
            _reticleGroup.alpha = Mathf.MoveTowards(_reticleGroup.alpha, reticleTarget, dt * 4f);
            var reticleOn = _reticleGroup.alpha > 0.001f;
            if (_reticleCanvas.enabled != reticleOn) _reticleCanvas.enabled = reticleOn;
            if (reticleOn && !_paused)
            {
                var breathe = 1f + Mathf.Sin(now * 2.4f) * 0.035f;
                _reticle.localScale = new Vector3(breathe, breathe, 1);
                var eased = Mathf.SmoothStep(0, 1, Mathf.PingPong(now * 0.55f, 1f));
                _scanLine.anchoredPosition = new Vector2(0, -eased * _reticle.sizeDelta.y);
                var lc = Theme.Lime;
                _scanLineImg.color = new Color(lc.r, lc.g, lc.b, 0.55f + 0.45f * Mathf.Sin(eased * Mathf.PI));
            }
            if (_scanLineImg.enabled == _paused) _scanLineImg.enabled = !_paused;

            AnimateBoxes(now, dt);

            // progres (panel analisis + tombol tengah)
            _progressShown = Mathf.MoveTowards(_progressShown, _progress, dt * 1.6f);
            var arc = _paused ? 0f : _progressShown;
            if (!Mathf.Approximately(_shutterArc.fillAmount, arc)) _shutterArc.fillAmount = arc;
            var analyzing = !_paused && (_stage == "classify" || _stage == "validate");
            var coreScale = analyzing ? 0.9f + 0.06f * Mathf.Sin(now * 6f) : 1f;
            if (!Mathf.Approximately(_shutterCoreRect.localScale.x, coreScale)) _shutterCoreRect.localScale = new Vector3(coreScale, coreScale, 1);

            // panel analisis (disembunyikan saat kartu hasil tampil atau dijeda)
            var showPanel = !_paused && !_cardOpen && (_stage != "idle" || now < _panelHoldUntil);
            _panelGroup.alpha = Mathf.MoveTowards(_panelGroup.alpha, showPanel ? 1f : 0f, dt * 5f);
            var panelOn = _panelGroup.alpha > 0.001f;
            if (_panelCanvas.enabled != panelOn) _panelCanvas.enabled = panelOn;
            if (panelOn) AnimatePanel(now);

            // kartu hasil
            var cardTarget = _cardOpen ? 1f : 0f;
            if (!Mathf.Approximately(_cardT, cardTarget))
            {
                _cardT = Mathf.MoveTowards(_cardT, cardTarget, dt * (_cardOpen ? 3.2f : 5f));
                ApplyCard();
            }

            // notifikasi
            _toastGroup.alpha = Mathf.MoveTowards(_toastGroup.alpha, now < _toastUntil ? 1f : 0f, dt * 5f);

            // titik status AR berkedip pelan (kanvas anak sendiri)
            var td = _trackDot.color;
            _trackDot.color = new Color(td.r, td.g, td.b, 0.55f + 0.45f * Mathf.Abs(Mathf.Sin(now * 2f)));
        }

        void AnimatePanel(float now)
        {
            _ring.fillAmount = _progressShown;
            var pct = Mathf.RoundToInt(_progressShown * 100);
            if (pct != _pctShown)
            {
                _pctShown = pct;
                _ringPct.text = pct + "%";
            }
            if (_titleStage != _stage)
            {
                _titleStage = _stage;
                _panelTitle.text = _stage == "placed" ? Loc.T("HASIL TERVALIDASI", "VALIDATED RESULT") : Loc.T("MENGANALISIS", "ANALYZING");
            }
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
            _panelCanvas.enabled = true;
            AnimatePanel(1.2f);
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
