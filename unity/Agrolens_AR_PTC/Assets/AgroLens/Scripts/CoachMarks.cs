// Panduan singkat Scan AR: tampil otomatis saat pertama kali dibuka (disimpan di PlayerPrefs) dan dapat dibuka
// lagi lewat tombol Panduan di dok bawah. Tiga langkah: arahkan kamera, tahan sebentar, ketuk label.
using System;
using TMPro;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    public class CoachMarks : MonoBehaviour
    {
        const string SeenKey = "agrolens_coach_v1";

        public event Action Closed;
        public bool IsOpen { get; private set; }

        /// <summary>Belum pernah ditampilkan di HP ini.</summary>
        public static bool FirstRun => PlayerPrefs.GetInt(SeenKey, 0) == 0;

        RectTransform _root, _card;
        CanvasGroup _group;
        Canvas _canvas;
        float _t;

        static readonly (string id, string en, string subId, string subEn)[] Steps =
        {
            ("Arahkan kamera ke daun padi", "Point the camera at rice leaves",
                "Jarak ±30–50 cm dengan cahaya cukup.", "About 30–50 cm away in good light."),
            ("Tahan HP ±1,5 detik", "Hold the phone for ±1.5 seconds",
                "Label menempel otomatis saat hasil sudah stabil.", "The label sticks automatically once the result is stable."),
            ("Ketuk label untuk detail", "Tap a label for details",
                "Lihat validasi sensor IoT dan saran tindakan.", "See the IoT sensor check and recommended actions."),
        };

        void OnEnable() => Loc.Changed += Rebuild;
        void OnDisable() => Loc.Changed -= Rebuild;

        public void Build(RectTransform canvasRoot)
        {
            _root = Ui.Node("CoachMarks", canvasRoot).Fill();
            _root.SetAsLastSibling();
            _canvas = Ui.SubCanvas(_root.gameObject, interactive: true);
            _group = _root.gameObject.AddComponent<CanvasGroup>();
            var back = Ui.Image(_root, "Backdrop", null, new Color(0.01f, 0.03f, 0.02f, 0.66f));
            back.rectTransform.Fill();
            back.raycastTarget = true; // ketukan tidak tembus ke HUD / label di belakang
            Rebuild();
            _t = 0;
            Apply();
        }

        void Rebuild()
        {
            if (_root == null) return;
            if (_card != null) Destroy(_card.gameObject);

            var card = Ui.Panel(_root, "Card", Theme.Paper, 26);
            card.raycastTarget = true;
            _card = card.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), new Vector2(0, 10), new Vector2(326, 10));
            Ui.Column(card.gameObject, 12, new RectOffset(22, 22, 26, 18));
            Ui.FitHeight(card.gameObject).horizontalFit = ContentSizeFitter.FitMode.Unconstrained;

            var accent = Ui.Panel(_card, "Accent", Theme.Lime, 3);
            accent.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            accent.rectTransform.Place(new Vector2(0.5f, 1), new Vector2(0.5f, 1), new Vector2(0, -9), new Vector2(46, 5));

            var cap = Ui.Text(_card, "Cap", Loc.T("PANDUAN SINGKAT", "QUICK GUIDE"), 10, Theme.Leaf, FontStyles.Bold);
            cap.characterSpacing = 8;
            var title = Ui.Text(_card, "Title", Loc.T("Cek kesehatan padi dengan AR", "Check rice health with AR"), 21, Theme.Ink, FontStyles.Bold);
            title.overflowMode = TextOverflowModes.Overflow;

            for (var i = 0; i < Steps.Length; i++)
            {
                var s = Steps[i];
                var row = Ui.Node("Step" + i, _card);
                Ui.Row(row.gameObject, 12, new RectOffset(0, 0, 2, 2), TextAnchor.UpperLeft);
                var num = Ui.Image(row, "Num", Sprites.Circle, Theme.Lime);
                Ui.Size(num, 30, 30);
                var n = Ui.Text(num.transform, "N", (i + 1).ToString(), 14, Theme.Ink, FontStyles.Bold, TextAlignmentOptions.Center);
                n.rectTransform.Fill();
                var col = Ui.Node("Col", row);
                Ui.Column(col.gameObject, 2);
                Ui.Size(col, flexW: 1);
                var a = Ui.Text(col, "Title", Loc.T(s.id, s.en), 14.5f, Theme.Ink, FontStyles.Bold);
                a.overflowMode = TextOverflowModes.Overflow;
                var b = Ui.Text(col, "Sub", Loc.T(s.subId, s.subEn), 12.5f, Theme.Sub);
                b.overflowMode = TextOverflowModes.Overflow;
            }

            Ui.Size(Ui.Node("Space", _card), h: 2);
            var go = Ui.Button(_card, "Start", Loc.T("Mulai Scan", "Start Scanning"), Theme.Leaf, Color.white, 23, 15, Hide);
            Ui.Size(go, h: 46);
            var foot = Ui.Text(_card, "Foot", Loc.T("Buka lagi kapan saja lewat tombol Panduan.", "Open it again anytime with the Guide button."),
                11, new Color(0, 0, 0, 0.45f), FontStyles.Normal, TextAlignmentOptions.Center);
            foot.overflowMode = TextOverflowModes.Overflow;
            LayoutRebuilder.ForceRebuildLayoutImmediate(_card);
            Apply();
        }

        public void Show()
        {
            IsOpen = true;
            _root.gameObject.SetActive(true);
            PlayerPrefs.SetInt(SeenKey, 1);
            PlayerPrefs.Save();
        }

        public void Hide()
        {
            if (!IsOpen) return;
            IsOpen = false;
            Closed?.Invoke();
        }

        /// <summary>Untuk pratinjau: buka langsung tanpa animasi (tidak menandai sudah dilihat).</summary>
        public void ShowImmediate()
        {
            IsOpen = true;
            _root.gameObject.SetActive(true);
            _t = 1;
            Apply();
            LayoutRebuilder.ForceRebuildLayoutImmediate(_card);
        }

        void Update()
        {
            if (_root == null) return;
            var target = IsOpen ? 1f : 0f;
            if (Mathf.Approximately(_t, target))
            {
                if (!IsOpen && _root.gameObject.activeSelf) _root.gameObject.SetActive(false);
                return;
            }
            _t = Mathf.MoveTowards(_t, target, Time.unscaledDeltaTime * 4f);
            Apply();
        }

        void Apply()
        {
            if (_group == null) return;
            _group.alpha = _t;
            _group.blocksRaycasts = IsOpen;
            var s = IsOpen ? Mathf.Lerp(0.9f, 1f, Ui.EaseOutBack(_t)) : Mathf.Lerp(0.96f, 1f, _t);
            if (_card != null) _card.localScale = new Vector3(s, s, 1);
            _canvas.enabled = _t > 0.001f || IsOpen;
        }
    }
}
