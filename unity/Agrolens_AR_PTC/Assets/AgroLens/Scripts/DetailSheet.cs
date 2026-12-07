// Lembar detail yang muncul saat label AR diketuk: diagnosis kamera, validasi sensor IoT (tiap sensor),
// penyebab daun menguning, dan semua saran tindakan bernomor. Isi sama dengan lembar detail di Flutter.
using System;
using TMPro;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    public class DetailSheet : MonoBehaviour
    {
        public static string Disclaimer => Loc.T(
            "Hasil ini adalah informasi pendukung, bukan pengganti pemeriksaan oleh ahli/penyuluh pertanian.",
            "This result is supporting information, not a substitute for an examination by an agricultural expert/extension officer.");

        static string LevelName(string l) => l switch
        {
            "tinggi" => Loc.T("tinggi", "high"),
            "sedang" => Loc.T("sedang", "medium"),
            "rendah" => Loc.T("rendah", "low"),
            _ => l,
        };

        void OnEnable() => Loc.Changed += Relabel;
        void OnDisable() => Loc.Changed -= Relabel;

        // Bahasa berganti saat lembar terbuka: isi ditulis ulang (teks dari Flutter tetap seperti saat dikirim).
        void Relabel()
        {
            if (IsOpen && _result != null) Fill(_result);
        }

        public event Action<ResultMsg> AskPressed;
        public event Action Closed;

        public bool IsOpen { get; private set; }

        RectTransform _sheet, _content;
        CanvasGroup _backdrop;
        ScrollRect _scroll;
        ResultMsg _result;
        float _t; // 0 = tertutup, 1 = terbuka

        public void Build(RectTransform canvasRoot)
        {
            var root = Ui.Node("DetailSheet", canvasRoot).Fill();
            root.SetAsLastSibling();

            var back = Ui.Image(root, "Backdrop", null, new Color(0, 0, 0, 0.45f));
            back.rectTransform.Fill();
            back.raycastTarget = true;
            back.gameObject.AddComponent<Button>().onClick.AddListener(Hide);
            _backdrop = back.gameObject.AddComponent<CanvasGroup>();

            var sheet = Ui.Panel(root, "Sheet", Theme.Paper, 26);
            sheet.raycastTarget = true;
            _sheet = sheet.rectTransform;
            _sheet.anchorMin = new Vector2(0, 0);
            _sheet.anchorMax = new Vector2(1, 0.8f);
            _sheet.pivot = new Vector2(0.5f, 1);
            _sheet.offsetMin = new Vector2(0, -30); // sudut bawah tersembunyi di luar layar
            _sheet.offsetMax = Vector2.zero;

            var handle = Ui.Panel(_sheet, "Handle", new Color(0, 0, 0, 0.18f), 2);
            handle.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -10), new Vector2(42, 4));

            var view = Ui.Node("Viewport", _sheet).Fill(0, 22, 0, 30);
            view.gameObject.AddComponent<RectMask2D>();
            var hit = view.gameObject.AddComponent<Image>();
            hit.color = Color.clear; // area seret untuk ScrollRect
            _content = Ui.Node("Content", view);
            _content.anchorMin = new Vector2(0, 1);
            _content.anchorMax = new Vector2(1, 1);
            _content.pivot = new Vector2(0.5f, 1);
            _content.sizeDelta = Vector2.zero;
            Ui.Column(_content.gameObject, 8, new RectOffset(22, 22, 8, 28));
            Ui.FitHeight(_content.gameObject);

            _scroll = view.gameObject.AddComponent<ScrollRect>();
            _scroll.viewport = view;
            _scroll.content = _content;
            _scroll.horizontal = false;
            _scroll.movementType = ScrollRect.MovementType.Elastic;
            _scroll.scrollSensitivity = 30;

            _t = 0;
            Apply();
            root.gameObject.SetActive(false);
        }

        public void Show(ResultMsg r)
        {
            _result = r;
            Fill(r);
            IsOpen = true;
            _sheet.parent.gameObject.SetActive(true);
            _scroll.verticalNormalizedPosition = 1;
        }

        public void Hide()
        {
            if (!IsOpen) return;
            IsOpen = false;
            Closed?.Invoke();
        }

        void Update()
        {
            if (_sheet == null) return;
            var target = IsOpen ? 1f : 0f;
            if (Mathf.Approximately(_t, target))
            {
                if (!IsOpen && _sheet.parent.gameObject.activeSelf) _sheet.parent.gameObject.SetActive(false);
                return;
            }
            _t = Mathf.MoveTowards(_t, target, Time.unscaledDeltaTime * 4.5f);
            Apply();
        }

        void Apply()
        {
            var e = IsOpen ? Ui.EaseOutCubic(_t) : _t * _t;
            var h = ((RectTransform)_sheet.parent).rect.height * 0.8f + 30;
            _sheet.anchoredPosition = new Vector2(0, -(1f - e) * h);
            _backdrop.alpha = e;
            _backdrop.blocksRaycasts = IsOpen;
        }

        /// <summary>Untuk pratinjau: buka langsung tanpa animasi, lalu gulir ke posisi [scroll] (1 = atas, 0 = bawah).</summary>
        public void ShowImmediate(ResultMsg r, float scroll = 1f)
        {
            Show(r);
            _t = 1;
            Apply();
            Canvas.ForceUpdateCanvases();
            LayoutRebuilder.ForceRebuildLayoutImmediate(_content);
            _scroll.verticalNormalizedPosition = scroll;
        }

        // ------------------------------------------------------------------ isi

        void Fill(ResultMsg r)
        {
            Ui.Clear(_content);
            var color = !string.IsNullOrEmpty(r.color) ? Theme.Hex(r.color) : Theme.ForLabel(r.label);
            var title = PlantLabel.TitleOf(r);

            // judul
            var head = Ui.Node("Head", _content);
            Ui.Row(head.gameObject, 10);
            var dot = Ui.Image(head, "Dot", Sprites.Circle, color);
            Ui.Size(dot, 14, 14);
            var t = Ui.Text(head, "Title", title, 23, Theme.Ink, FontStyles.Bold);
            Ui.Size(t, flexW: 1);

            var pct = Mathf.RoundToInt(Mathf.Clamp01(r.score) * 100);
            Text($"{Theme.TermText(r)} · {Loc.T("keyakinan", "confidence")} {pct}%{(string.IsNullOrEmpty(r.level) ? "" : $" ({LevelName(r.level)})")}",
                14, Theme.Ink, FontStyles.Bold);
            var risk = Theme.RiskText(r.risk);
            if (risk != null) Text(risk, 13, Theme.RiskColor(r.risk), FontStyles.Bold);
            if (risk != null && !string.IsNullOrEmpty(r.riskWhy)) Text(r.riskWhy, 12, Theme.Sub);
            Text(Loc.T("Diagnosis dari kamera: YOLO dan MobileNetV3 mencocokkan gambar dengan dataset gambar penyakit padi. " +
                       "AR hanya menampilkan hasilnya.",
                       "Camera diagnosis: YOLO and MobileNetV3 match the image against a dataset of rice disease images. " +
                       "AR only displays the result."), 12, Theme.Sub);

            // validasi sensor
            Cap(Loc.T("VALIDASI SENSOR IoT", "IoT SENSOR VALIDATION"));
            var c = r.check;
            if (c == null || string.IsNullOrEmpty(c.h))
            {
                Text(Loc.T("Belum ada validasi sensor untuk hasil ini.", "No sensor validation for this result yet."), 13.5f, Theme.Ink);
            }
            else
            {
                VerdictPill(c);
                if (!string.IsNullOrEmpty(c.s)) Text(c.s, 13.5f, Theme.Ink);
                if (c.c != null)
                {
                    foreach (var k in c.c) CheckRow(k);
                }
                if (c.Yellowing)
                {
                    Spacer(6);
                    Text(c.y > 0
                            ? Loc.T($"Daun menguning (±{c.y}% area kuning): kemungkinan penyebab", $"Yellowing leaves (±{c.y}% yellow area): possible causes")
                            : Loc.T("Daun menguning: kemungkinan penyebab", "Yellowing leaves: possible causes"),
                        13.5f, Theme.Ink, FontStyles.Bold);
                    foreach (var p in c.p) Bullet(p);
                }
                if (c.o != null && c.o.Length > 0)
                {
                    Spacer(6);
                    Text(Loc.T("Kemungkinan penyakit lain", "Other possible diseases"), 13.5f, Theme.Ink, FontStyles.Bold);
                    Text(Loc.T("Juga terdeteksi kamera dengan keyakinan lebih rendah. Diagnosis utama tetap hasil di atas.",
                               "Also detected by the camera with lower confidence. The main diagnosis is still the result above."), 12, Theme.Sub);
                    foreach (var o in c.o) AltRow(o);
                }
            }

            // saran
            Cap(Loc.T("SARAN TINDAKAN", "RECOMMENDED ACTIONS"));
            var advice = r.advice ?? Array.Empty<string>();
            if (advice.Length == 0) Text(Loc.T("Tidak ada saran khusus. Lanjutkan pemantauan rutin.", "No specific advice. Continue routine monitoring."), 13.5f, Theme.Ink);
            for (var i = 0; i < advice.Length; i++) Numbered(i + 1, advice[i], color);

            Spacer(10);
            var buttons = Ui.Node("Buttons", _content);
            Ui.Row(buttons.gameObject, 10);
            var ask = Ui.Button(buttons, "Ask", Loc.T("Tanya AgroLens", "Ask AgroLens"), Theme.Leaf, Color.white, 22, 14, () => AskPressed?.Invoke(_result));
            Ui.Size(ask, h: 46, flexW: 1);
            var close = Ui.Button(buttons, "Close", Loc.T("Tutup", "Close"), Theme.PaperTint, Theme.Ink, 22, 14, Hide);
            Ui.Size(close, 110, 46);

            Spacer(6);
            Text(Disclaimer, 11, new Color(0, 0, 0, 0.45f));
            LayoutRebuilder.ForceRebuildLayoutImmediate(_content);
        }

        TextMeshProUGUI Text(string s, float size, Color color, FontStyles style = FontStyles.Normal)
        {
            var t = Ui.Text(_content, "Text", s, size, color, style);
            t.overflowMode = TextOverflowModes.Overflow;
            return t;
        }

        void Cap(string s)
        {
            Spacer(10);
            var t = Text(s, 11, new Color(0, 0, 0, 0.5f), FontStyles.Bold);
            t.characterSpacing = 8;
        }

        void Spacer(float h) => Ui.Size(Ui.Node("Space", _content), h: h);

        void VerdictPill(ValidationMsg c)
        {
            var (bg, fg) = Theme.Verdict(c.v);
            var wrap = Ui.Node("PillRow", _content);
            Ui.Row(wrap.gameObject, 0);
            var (pill, _) = Ui.Pill(wrap, "Pill", bg, 15);
            Ui.Row(pill.gameObject, 7, new RectOffset(10, 12, 6, 6));
            var d = Ui.Image(pill, "Dot", Sprites.Circle, fg);
            Ui.Size(d, 9, 9);
            var t = Ui.Text(pill, "Text", c.h, 13.5f, fg, FontStyles.Bold);
            t.enableWordWrapping = false;
        }

        void AltRow(AltMsg o)
        {
            var (card, _) = Ui.Pill(_content, "Alt", Theme.PaperTint, 14);
            Ui.Row(card.gameObject, 10, new RectOffset(12, 12, 10, 10), TextAnchor.UpperLeft);
            var dot = Ui.Image(card, "Dot", Sprites.Circle, Theme.ForLabel(o.l));
            Ui.Size(dot, 11, 11);
            var col = Ui.Node("Col", card);
            Ui.Column(col.gameObject, 4);
            Ui.Size(col, flexW: 1);
            var name = Ui.Text(col, "Name", $"{Theme.NameOf(o.l)} · {Mathf.RoundToInt(o.sc * 100)}%", 14, Theme.Ink, FontStyles.Bold);
            name.overflowMode = TextOverflowModes.Overflow;
            var (bg, fg) = Theme.Verdict(o.v);
            var wrap = Ui.Node("PillRow", col);
            Ui.Row(wrap.gameObject, 0);
            var (pill, _) = Ui.Pill(wrap, "Pill", bg, 10);
            Ui.Row(pill.gameObject, 5, new RectOffset(8, 10, 3, 3));
            var d = Ui.Image(pill, "Dot", Sprites.Circle, fg);
            Ui.Size(d, 7, 7);
            var h = Ui.Text(pill, "Text", o.h, 12, fg, FontStyles.Bold);
            h.enableWordWrapping = false;
            if (!string.IsNullOrEmpty(o.s))
            {
                var s = Ui.Text(col, "Summary", o.s, 12.5f, Theme.Sub);
                s.overflowMode = TextOverflowModes.Overflow;
            }
        }

        void CheckRow(CheckMsg k)
        {
            var row = Ui.Node("Check", _content);
            Ui.Row(row.gameObject, 10, new RectOffset(0, 0, 4, 0), TextAnchor.UpperLeft);
            var badge = Ui.Image(row, "Badge", Sprites.Circle, Theme.CheckColor(k.k));
            Ui.Size(badge, 12, 12);
            var col = Ui.Node("Col", row);
            Ui.Column(col.gameObject, 2);
            Ui.Size(col, flexW: 1);
            var a = Ui.Text(col, "Name", $"{k.s}: {k.v}", 13.5f, Theme.Ink, FontStyles.Bold);
            a.overflowMode = TextOverflowModes.Overflow;
            var b = Ui.Text(col, "Text", k.t, 12.5f, Theme.Sub);
            b.overflowMode = TextOverflowModes.Overflow;
        }

        void Bullet(string s)
        {
            var row = Ui.Node("Bullet", _content);
            Ui.Row(row.gameObject, 8, new RectOffset(4, 0, 0, 0), TextAnchor.UpperLeft);
            var d = Ui.Image(row, "Dot", Sprites.Circle, Theme.Hex("#C28A00"));
            Ui.Size(d, 6, 6);
            var t = Ui.Text(row, "Text", s, 13, Theme.Ink);
            t.overflowMode = TextOverflowModes.Overflow;
            Ui.Size(t, flexW: 1);
        }

        void Numbered(int n, string s, Color accent)
        {
            var row = Ui.Node("Advice", _content);
            Ui.Row(row.gameObject, 10, new RectOffset(0, 0, 2, 2), TextAnchor.UpperLeft);
            var badge = Ui.Image(row, "Num", Sprites.Circle, new Color(accent.r, accent.g, accent.b, 0.18f));
            Ui.Size(badge, 24, 24);
            var num = Ui.Text(badge.transform, "N", n.ToString(), 12, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center);
            num.rectTransform.Fill();
            var t = Ui.Text(row, "Text", s, 14, Theme.Ink);
            t.overflowMode = TextOverflowModes.Overflow;
            Ui.Size(t, flexW: 1);
        }
    }
}
