// Label 3D yang menempel pada Anchor ARCore di titik tanaman: kartu (keyakinan, nama penyakit, status, saran
// utama, hasil validasi sensor), tiang, dan cincin berdenyut di permukaan. Kartu selalu menghadap kamera,
// ukurannya menyesuaikan jarak agar tetap terbaca, dan dapat diketuk untuk membuka detail. Saat ditempel atau
// diperbarui muncul gelombang cincin. Posisi label dikunci di bagian yang terdeteksi penyakit (ScanController.RefineLabels).
using System;
using System.Collections.Generic;
using TMPro;
using UnityEngine;
using UnityEngine.UI;
using UnityEngine.XR.ARFoundation;

namespace AgroLens.AR
{
    public class PlantLabel : MonoBehaviour
    {
        const float UnitsToMeters = 0.00055f; // 1 unit UI = 0,55 mm -> kartu 250 unit ≈ 14 cm
        const float CardWidth = 250f;
        const float PoleHeight = 70f;

        public ResultMsg Result { get; private set; }
        public string Method { get; set; } = "";
        public float Distance { get; private set; }

        /// <summary>Anchor ARCore tempat label diikat (null pada mode demo).</summary>
        public ARAnchor Anchor { get; set; }

        /// <summary>Area kartu di layar (piksel), untuk mengatur label yang saling menutupi.</summary>
        public Rect ScreenRect { get; private set; }

        // asal penempatan: posisi kamera, garis pandang, dan kotak tanaman di layar saat foto diambil
        public Pose PlacedFrom { get; private set; }
        public Ray PlacedRay { get; private set; }
        public Rect PlacedBox { get; private set; }
        public float PlacedAt { get; private set; }

        /// <summary>Jumlah titik fitur yang menentukan kedalaman label (0 = perkiraan / bidang).</summary>
        public int DepthPoints { get; set; }

        /// <summary>
        /// Seberapa pasti jarak label (0 = perkiraan; 10 ke atas = pasti, label dikunci). Jarak label hanya diganti
        /// oleh bukti yang lebih kuat (ScanController.RefineLabels).
        /// </summary>
        public float Evidence { get; set; }

        /// <summary>Bagian gambar rujukan untuk jarak dari gerak HP (null = tidak tersedia, mis. permukaan polos).</summary>
        public MotionRef Motion { get; private set; }

        /// <summary>Jarak dari gerak HP yang sudah ditemukan untuk penempatan ini (paling banyak 12 terakhir).</summary>
        public readonly List<MotionEstimate> Estimates = new List<MotionEstimate>();

        /// <summary>Toast "posisi label disesuaikan" sudah ditampilkan untuk label ini.</summary>
        public bool CorrectionShown { get; set; }

        /// <summary>
        /// Posisi label dikunci di bagian yang terdeteksi: [SetDepthPosition] tidak berlaku lagi, dan hanya anchor
        /// ARCore yang menjaga label tetap di tempatnya.
        /// </summary>
        public bool Locked { get; private set; }

        public void Lock() => Locked = true;

        // geser halus ke jarak yang lebih tepat (posisi lokal terhadap anchor)
        Vector3 _glideTo;
        bool _gliding;

        // Kunci lokasi (ScanController.UpdateStability): posisi anchor frame sebelumnya, dan sampai kapan label
        // disembunyikan karena ARCore baru saja menggeser anchor-nya secara mendadak.
        public Vector3 LastAnchorPos { get; set; }
        public bool HasAnchorPos { get; set; }
        public float HoldUntil { get; set; }

        /// <summary>Pindahkan label (beserta anchor barunya) ke titik lain, mis. hasil scan baru menunjuk bagian lain.</summary>
        public void MoveTo(Transform newAnchor, Vector3 world)
        {
            transform.SetParent(newAnchor, true);
            transform.SetPositionAndRotation(world, Quaternion.identity);
            HasAnchorPos = false;
            Locked = false;
            _gliding = false;
        }

        Image _burst;
        float _burstAt;

        Camera _cam;
        Action<PlantLabel> _onTap;
        Transform _pivot;
        RectTransform _canvasRect, _card;
        Canvas _canvas;
        Image _ring, _ringTrack, _statusChip, _verdictDot, _pole, _accent, _shadow;
        static readonly Vector3[] Corners = new Vector3[4];
        TextMeshProUGUI _pct, _title, _status, _distance, _advice, _verdict, _detail, _cap;
        GameObject _body;
        RectTransform _groundPulse, _groundRing;
        Image _groundPulseImg, _groundRingImg, _groundDot;
        float _born, _lastDistText, _compactT;
        bool _compact, _hidden;

        /// <summary>Kartu disembunyikan (tertutup label lain); cincin di tanaman tetap tampil.</summary>
        public bool Hidden
        {
            get => _hidden;
            set
            {
                if (_hidden == value) return;
                _hidden = value;
                _canvas.enabled = !value;
            }
        }

        public bool Compact
        {
            get => _compact;
            set
            {
                if (_compact == value) return;
                _compact = value;
                _body.SetActive(!value);
                LayoutRebuilder.ForceRebuildLayoutImmediate(_card);
                FitShadow();
            }
        }

        public static PlantLabel Create(Transform parent, Vector3 position, ResultMsg r, Camera cam, Action<PlantLabel> onTap)
        {
            var go = new GameObject("PlantLabel " + (r.id ?? ""));
            go.transform.SetParent(parent, true);
            go.transform.SetPositionAndRotation(position, Quaternion.identity);
            var l = go.AddComponent<PlantLabel>();
            l._cam = cam;
            l._onTap = onTap;
            l.Build();
            l.Apply(r);
            return l;
        }

        void Build()
        {
            _born = Time.unscaledTime;

            // cincin di permukaan (kanvas mendatar)
            var ground = new GameObject("Ground", typeof(RectTransform));
            ground.transform.SetParent(transform, false);
            ground.transform.localRotation = Quaternion.Euler(90, 0, 0);
            ground.transform.localScale = Vector3.one * UnitsToMeters;
            var gc = ground.AddComponent<Canvas>();
            gc.renderMode = RenderMode.WorldSpace;
            ((RectTransform)ground.transform).sizeDelta = new Vector2(200, 200);
            _groundPulseImg = Ui.Image(ground.transform, "Pulse", Sprites.RingThin, Color.white);
            _groundPulse = _groundPulseImg.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(150, 150));
            _groundRingImg = Ui.Image(ground.transform, "Ring", Sprites.Ring, Color.white);
            _groundRing = _groundRingImg.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(64, 64));
            _groundDot = Ui.Image(ground.transform, "Dot", Sprites.Circle, Color.white);
            _groundDot.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(18, 18));
            _burst = Ui.Image(ground.transform, "Burst", Sprites.RingThin, Color.white); // gelombang saat ditempel
            _burst.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(150, 150));
            _burstAt = Time.unscaledTime;

            // kartu (kanvas tegak yang menghadap kamera)
            _pivot = new GameObject("Pivot").transform;
            _pivot.SetParent(transform, false);
            var cgo = new GameObject("Card Canvas", typeof(RectTransform));
            cgo.transform.SetParent(_pivot, false);
            _canvas = cgo.AddComponent<Canvas>();
            _canvas.renderMode = RenderMode.WorldSpace;
            _canvas.worldCamera = _cam;
            cgo.AddComponent<CanvasScaler>().dynamicPixelsPerUnit = 4;
            cgo.AddComponent<GraphicRaycaster>();
            _canvasRect = (RectTransform)cgo.transform;
            _canvasRect.pivot = new Vector2(0.5f, 0f);
            _canvasRect.sizeDelta = new Vector2(CardWidth + 20, 260);
            _canvasRect.localScale = Vector3.one * UnitsToMeters;

            _pole = Ui.Image(_canvasRect, "Pole", Sprites.VFade, Color.white);
            _pole.rectTransform.Place(new Vector2(0.5f, 0), new Vector2(0.5f, 0), Vector2.zero, new Vector2(4, PoleHeight));

            // kartu: tinggi mengikuti isi
            _shadow = Ui.Image(_canvasRect, "Shadow", Sprites.Glow, new Color(0, 0, 0, 0.32f)); // di belakang kartu
            _shadow.rectTransform.anchorMin = _shadow.rectTransform.anchorMax = new Vector2(0.5f, 0);
            _shadow.rectTransform.pivot = new Vector2(0.5f, 0);
            var cardImg = Ui.Panel(_canvasRect, "Card", Theme.Paper, 24);
            cardImg.raycastTarget = true;
            _card = cardImg.rectTransform;
            _card.anchorMin = _card.anchorMax = new Vector2(0.5f, 0);
            _card.pivot = new Vector2(0.5f, 0);
            _card.anchoredPosition = new Vector2(0, PoleHeight - 2);
            _card.sizeDelta = new Vector2(CardWidth, 100);
            var btn = cardImg.gameObject.AddComponent<Button>();
            btn.transition = Selectable.Transition.None;
            btn.onClick.AddListener(() => _onTap?.Invoke(this));
            Ui.Column(cardImg.gameObject, 9, new RectOffset(14, 14, 14, 12));
            var fitter = Ui.FitHeight(cardImg.gameObject);
            fitter.horizontalFit = ContentSizeFitter.FitMode.Unconstrained;

            _accent = Ui.Panel(_card, "Accent", Theme.Lime, 3);
            _accent.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            _accent.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -6), new Vector2(56, 5));

            // baris utama: cincin keyakinan + nama + status
            var head = Ui.Node("Head", _card);
            Ui.Row(head.gameObject, 12);
            _ringTrack = Ui.Image(head, "RingTrack", Sprites.Ring, new Color(0, 0, 0, 0.08f));
            Ui.Size(_ringTrack, 54, 54);
            _ring = Ui.Image(_ringTrack.transform, "Ring", Sprites.Ring, Theme.Lime);
            _ring.rectTransform.Fill();
            _ring.type = Image.Type.Filled;
            _ring.fillMethod = Image.FillMethod.Radial360;
            _ring.fillOrigin = (int)Image.Origin360.Top;
            _pct = Ui.Text(_ringTrack.transform, "Pct", "", 14, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center);
            _pct.rectTransform.Fill();

            var col = Ui.Node("Col", head);
            Ui.Column(col.gameObject, 5);
            Ui.Size(col, flexW: 1);
            _title = Ui.Text(col, "Title", "", 18, Theme.Ink, FontStyles.Bold);
            _title.lineSpacing = -8; // nama panjang (mis. Hawar Daun Bakteri) boleh 2 baris
            var row = Ui.Node("StatusRow", col);
            Ui.Row(row.gameObject, 8);
            var (chip, chipBg) = Ui.Pill(row, "Chip", Theme.Lime, 9);
            _statusChip = chipBg;
            Ui.Row(chip.gameObject, 0, new RectOffset(9, 9, 3, 3));
            _status = Ui.Text(chip, "Text", "", 11.5f, Color.white, FontStyles.Bold);
            _status.enableWordWrapping = false;
            _distance = Ui.Text(row, "Distance", "", 12, Theme.Sub);
            _distance.enableWordWrapping = false;
            Ui.Size(_distance, 40);

            // isi: saran utama + validasi sensor (disembunyikan pada mode ringkas)
            _body = Ui.Node("Body", _card).gameObject;
            Ui.Column(_body, 8);
            var div = Ui.Image(_body.transform, "Divider", null, new Color(0, 0, 0, 0.08f));
            Ui.Size(div, h: 1);
            var adviceBox = Ui.Panel(_body.transform, "Advice", Theme.PaperTint, 12);
            Ui.Column(adviceBox.gameObject, 2, new RectOffset(10, 10, 8, 8));
            var cap = _cap = Ui.Text(adviceBox.transform, "Cap", "", 9.5f, Theme.Leaf, FontStyles.Bold);
            cap.characterSpacing = 6;
            _advice = Ui.Text(adviceBox.transform, "Text", "", 13, Theme.Ink);
            var foot = Ui.Node("Foot", _body.transform);
            Ui.Row(foot.gameObject, 6);
            _verdictDot = Ui.Image(foot, "Dot", Sprites.Circle, Theme.Lime);
            Ui.Size(_verdictDot, 9, 9);
            _verdict = Ui.Text(foot, "Verdict", "", 12, Theme.Ink, FontStyles.Bold);
            _verdict.enableWordWrapping = false;
            Ui.Size(_verdict, flexW: 1);
            _detail = Ui.Text(foot, "Detail", "", 12, Theme.Leaf, FontStyles.Bold, TextAlignmentOptions.Right);
            _detail.enableWordWrapping = false;
            Ui.Size(_detail, 66);
        }

        /// <summary>Judul dari label kelas (ikut bahasa tampilan); bila label tidak dikenal, judul dari Flutter.</summary>
        public static string TitleOf(ResultMsg r) =>
            r.label == "Healthy" ? Loc.T("Padi Sehat", "Healthy Rice") :
            Theme.IsKnown(r.label) ? Theme.NameOf(r.label) :
            !string.IsNullOrEmpty(r.title) ? r.title : Theme.NameOf(r.label);

        void OnEnable() => Loc.Changed += Relabel;
        void OnDisable() => Loc.Changed -= Relabel;

        // Bahasa berganti: teks tetap dan nama/status ditulis ulang. Saran dan hasil validasi sensor
        // berasal dari Flutter, sehingga label yang sudah tertempel tetap memakai bahasa saat ditempel.
        void Relabel()
        {
            if (Result != null) Apply(Result);
        }

        public void Apply(ResultMsg r)
        {
            Result = r;
            _cap.text = Loc.T("SARAN TINDAKAN", "RECOMMENDED ACTION");
            _detail.text = Loc.T("Detail  >", "Details  >");
            var color = !string.IsNullOrEmpty(r.color) ? Theme.Hex(r.color) : Theme.ForLabel(r.label);
            var title = TitleOf(r);
            var pct = Mathf.RoundToInt(Mathf.Clamp01(r.score) * 100);

            _ring.color = color;
            _ring.fillAmount = Mathf.Clamp01(r.score);
            _pct.text = pct + "%";
            _title.text = title;
            _statusChip.color = color;
            _status.color = Theme.OnColor(color);
            _status.text = Theme.TermText(r); // istilah PHM v5; tingkat keyakinan ada di cincin dan lembar detail
            _accent.color = color;
            _pole.color = color;
            _groundRingImg.color = new Color(1, 1, 1, 0.95f);
            _groundDot.color = color;
            _groundPulseImg.color = color;
            _burst.color = color;

            var tip = r.advice != null && r.advice.Length > 0 ? r.advice[0] : null;
            _advice.text = Shorten(tip ?? Loc.T("Tidak ada saran khusus.", "No specific advice."), 96);
            if (r.check != null && !string.IsNullOrEmpty(r.check.h))
            {
                var (_, fg) = Theme.Verdict(r.check.v);
                _verdictDot.color = fg;
                _verdict.color = fg;
                _verdict.text = r.check.h;
            }
            else
            {
                _verdictDot.color = new Color(0, 0, 0, 0.3f);
                _verdict.color = Theme.Sub;
                _verdict.text = Loc.T("Belum divalidasi sensor", "Not sensor-validated yet");
            }
            LayoutRebuilder.ForceRebuildLayoutImmediate(_card);
            FitShadow();
        }

        /// <summary>
        /// Catat asal penempatan: posisi kamera, garis pandang, dan kotak tanaman saat foto diambil, cara jaraknya
        /// ditentukan, dan bagian gambar rujukan untuk jarak dari gerak HP. Label belum dikunci.
        /// </summary>
        public void SetPlacement(Pose cam, Ray ray, Rect box, string method, int points, float evidence, MotionRef motion)
        {
            PlacedFrom = cam;
            PlacedRay = ray;
            PlacedBox = box;
            PlacedAt = Time.unscaledTime;
            Method = method;
            DepthPoints = points;
            Evidence = evidence;
            Motion = motion;
            Estimates.Clear();
            Locked = false;
        }

        /// <summary>
        /// Pindahkan label ke jarak yang lebih tepat pada garis pandang saat foto diambil (tetap terikat pada
        /// anchor-nya). Label digeser halus (±0,3 detik), tidak melompat: bila HP sudah bergeser, label tampak
        /// meluncur ke tanaman. Tidak berlaku setelah label dikunci.
        /// </summary>
        public void SetDepthPosition(Vector3 world)
        {
            if (Locked) return;
            var p = transform.parent;
            _glideTo = p != null ? p.InverseTransformPoint(world) : world;
            _gliding = true;
        }

        void Glide()
        {
            if (!_gliding) return;
            var lp = transform.localPosition;
            if ((lp - _glideTo).sqrMagnitude < 1e-8f)
            {
                transform.localPosition = _glideTo;
                _gliding = false;
                return;
            }
            transform.localPosition = Vector3.Lerp(lp, _glideTo, 1f - Mathf.Exp(-12f * Time.unscaledDeltaTime));
        }

        /// <summary>Gelombang cincin: label baru saja ditempel atau diperbarui.</summary>
        public void Pulse()
        {
            _burstAt = Time.unscaledTime;
            _burst.gameObject.SetActive(true);
        }

        /// <summary>Saran pada kartu dibatasi ±2 baris; teks lengkap ada di lembar detail.</summary>
        public static string Shorten(string s, int max)
        {
            if (s.Length <= max) return s;
            var cut = s.LastIndexOf(' ', max - 1);
            return s.Substring(0, cut > max / 2 ? cut : max - 1).TrimEnd(',', '.', ';') + "…";
        }

        void FitShadow()
        {
            _shadow.rectTransform.anchoredPosition = _card.anchoredPosition + new Vector2(0, -22);
            _shadow.rectTransform.sizeDelta = _card.rect.size + new Vector2(60, 50);
        }

        void LateUpdate()
        {
            Glide();
            Tick(Time.unscaledTime);
        }

        /// <summary>Menghadap kamera, skala menurut jarak, animasi muncul dan denyut. Dipanggil juga oleh pratinjau.</summary>
        public void Tick(float now)
        {
            var cam = _cam != null ? _cam : Camera.main;
            if (cam == null) return;
            var camPos = cam.transform.position;
            Distance = Vector3.Distance(camPos, transform.position);

            // hadap kamera (putaran datar penuh, kemiringan dibatasi ±25°)
            var dir = _pivot.position - camPos;
            if (dir.sqrMagnitude > 1e-6f)
            {
                var flat = new Vector3(dir.x, 0, dir.z);
                var yaw = flat.sqrMagnitude > 1e-6f ? Quaternion.LookRotation(flat) : _pivot.rotation;
                var pitch = Mathf.Clamp(-Mathf.Atan2(dir.y, flat.magnitude) * Mathf.Rad2Deg, -25f, 25f);
                var target = yaw * Quaternion.Euler(pitch * 0.6f, 0, 0);
                _pivot.rotation = Application.isPlaying ? Quaternion.Slerp(_pivot.rotation, target, 1f - Mathf.Exp(-12f * Time.unscaledDeltaTime)) : target;
            }

            // ukuran: tetap terbaca saat menjauh (setara ukuran layar di atas 0,6 m)
            var age = now - _born;
            var pop = Application.isPlaying ? Ui.EaseOutBack(age / 0.45f) : 1f;
            var distScale = Mathf.Clamp(Mathf.Pow(Distance / 0.6f, 0.85f), 0.75f, 2.2f); // makin jauh sedikit mengecil
            var compactScale = Mathf.Lerp(1f, 0.85f, _compactT);
            _pivot.localScale = Vector3.one * Mathf.Max(0.001f, pop * distScale * compactScale);
            _compactT = Mathf.MoveTowards(_compactT, _compact ? 1 : 0, Time.unscaledDeltaTime * 5f);

            // cincin berdenyut
            var p = (now * 0.7f) % 1f;
            _groundPulse.localScale = Vector3.one * (0.4f + 1.2f * p);
            var gc = _groundPulseImg.color;
            _groundPulseImg.color = new Color(gc.r, gc.g, gc.b, (1f - p) * 0.9f);
            _groundRing.parent.localScale = Vector3.one * UnitsToMeters * Mathf.Clamp(Distance / 0.6f, 0.8f, 2f) * (Application.isPlaying ? Ui.EaseOutCubic(age / 0.35f) : 1f);

            // gelombang cincin saat ditempel / diperbarui (0,8 detik, lalu dimatikan)
            if (_burst.gameObject.activeSelf)
            {
                var bt = Application.isPlaying ? (now - _burstAt) / 0.8f : 0.45f;
                if (bt >= 1f)
                {
                    _burst.gameObject.SetActive(false);
                }
                else
                {
                    _burst.rectTransform.localScale = Vector3.one * Mathf.Lerp(0.3f, 2.4f, Ui.EaseOutCubic(bt));
                    var bc = _burst.color;
                    _burst.color = new Color(bc.r, bc.g, bc.b, (1f - bt) * 0.95f);
                }
            }

            if (now - _lastDistText > 0.25f)
            {
                _lastDistText = now;
                _distance.text = Theme.Num(Distance, 1) + " m";
            }

            // area kartu di layar
            var corners = Corners;
            _card.GetWorldCorners(corners);
            var min = new Vector2(float.MaxValue, float.MaxValue);
            var max = new Vector2(float.MinValue, float.MinValue);
            var visible = true;
            foreach (var c in corners)
            {
                var s = cam.WorldToScreenPoint(c);
                if (s.z <= 0) visible = false;
                min = Vector2.Min(min, s);
                max = Vector2.Max(max, s);
            }
            ScreenRect = visible ? Rect.MinMaxRect(min.x, min.y, max.x, max.y) : Rect.zero;
        }

        /// <summary>Untuk pratinjau editor: atur kamera tanpa Play Mode.</summary>
        public void SetCamera(Camera cam)
        {
            _cam = cam;
            _canvas.worldCamera = cam;
        }
    }
}
