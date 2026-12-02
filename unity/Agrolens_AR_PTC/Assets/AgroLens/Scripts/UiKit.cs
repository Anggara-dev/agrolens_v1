// Tema warna, sprite prosedural (tanpa file gambar), dan pembantu membuat UI lewat kode.
using System.Collections.Generic;
using TMPro;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    public static class Theme
    {
        public static readonly Color Lime = Hex("#8DC21F"); // aksen AgroLens
        public static readonly Color Leaf = Hex("#2E6B34");
        public static readonly Color Ink = Hex("#1B1F1A");
        public static readonly Color Sub = new Color(0.106f, 0.122f, 0.102f, 0.62f);
        public static readonly Color Paper = Color.white;
        public static readonly Color PaperTint = Hex("#F1F5EE");
        public static readonly Color Glass = new Color(0.04f, 0.07f, 0.05f, 0.58f);
        public static readonly Color GlassLine = new Color(1f, 1f, 1f, 0.16f);
        public static readonly Color Muted = new Color(1f, 1f, 1f, 0.72f);

        public static Color Hex(string h) => ColorUtility.TryParseHtmlString(h, out var c) ? c : Color.white;

        public static Color ForLabel(string label) => label switch
        {
            "Blast" => Hex("#E53935"),
            "Blight" => Hex("#FB8C00"),
            "Brown Spot" => Hex("#8D6E63"),
            "Healthy" => Hex("#43A047"),
            "Tungro" => Hex("#FDD835"),
            _ => Lime,
        };

        public static bool IsKnown(string label) => label is "Blast" or "Blight" or "Brown Spot" or "Healthy" or "Tungro";

        public static string NameOf(string label) => label switch
        {
            "Blast" => Loc.T("Blas", "Blast"),
            "Blight" => Loc.T("Hawar Daun Bakteri", "Bacterial Leaf Blight"),
            "Brown Spot" => Loc.T("Bercak Cokelat", "Brown Spot"),
            "Healthy" => Loc.T("Sehat", "Healthy"),
            "Tungro" => "Tungro",
            _ => label ?? "-",
        };

        public static string StatusText(string s) => s switch
        {
            "terindikasi" => Loc.T("Indikasi", "Indicated"),
            "sehat" => Loc.T("Tampak sehat", "Looks healthy"),
            "waspada" => Loc.T("Dugaan", "Suspected"),
            _ => Loc.T("Belum pasti", "Not certain"),
        };

        /// <summary>Istilah hasil PHM v5 (sama dengan aplikasi Flutter); pesan lama tanpa term memakai status.</summary>
        public static string TermText(ResultMsg r) => r?.term switch
        {
            "indikasi" => Loc.T("Indikasi", "Indicated"),
            "dugaan" => Loc.T("Dugaan", "Suspected"),
            "tampak sehat" => Loc.T("Tampak sehat", "Looks healthy"),
            "belum dapat dipastikan" => Loc.T("Belum pasti", "Not certain"),
            _ => StatusText(r?.status),
        };

        /// <summary>Tingkat risiko lingkungan PHM v5; null bila tidak dikirim.</summary>
        public static string RiskText(string risk) => risk switch
        {
            "rendah" => Loc.T("Risiko rendah", "Low risk"),
            "sedang" => Loc.T("Risiko sedang", "Medium risk"),
            "tinggi" => Loc.T("Risiko tinggi", "High risk"),
            "tidak_dapat_dinilai" => Loc.T("Risiko belum dinilai", "Risk not assessed"),
            _ => null,
        };

        public static Color RiskColor(string risk) => risk switch
        {
            "tinggi" => Hex("#E53935"),
            "sedang" => Hex("#F59E0B"),
            "rendah" => Hex("#43A047"),
            _ => new Color(0, 0, 0, 0.45f),
        };

        /// <summary>Warna latar dan teks untuk hasil validasi sensor (sama dengan verdictStyle di Flutter).</summary>
        public static (Color bg, Color fg) Verdict(string v) => v switch
        {
            "didukung" or "sesuai" => (Hex("#DDF0D5"), Hex("#1E6B2A")),
            "sebagian" or "waspada" => (Hex("#F6E7B8"), Hex("#7A5600")),
            "tidak_didukung" => (Hex("#FBDADA"), Hex("#B02A2A")),
            _ => (Hex("#EEEEEE"), new Color(0, 0, 0, 0.55f)),
        };

        public static Color CheckColor(string k) => k switch
        {
            "mendukung" => Hex("#2E7D32"),
            "tidakMendukung" => Hex("#B02A2A"),
            "catatan" => Hex("#C28A00"),
            _ => new Color(0, 0, 0, 0.3f),
        };

        public static Color OnColor(Color c) => (0.299f * c.r + 0.587f * c.g + 0.114f * c.b) > 0.6f ? Ink : Color.white;

        /// <summary>Angka dengan koma desimal (format Indonesia).</summary>
        public static string Num(float v, int d = 1) => v.ToString("F" + d, System.Globalization.CultureInfo.InvariantCulture).Replace('.', Loc.En ? '.' : ',');
    }

    /// <summary>Sprite dibuat sekali saat dibutuhkan, agar proyek tidak bergantung pada file gambar.</summary>
    public static class Sprites
    {
        const int RoundR = 32;
        static Sprite _round, _circle, _ring, _ringThin, _arc, _glow, _vfade, _hglow, _dot, _play, _spark;

        /// <summary>Persegi sudut membulat (9-slice) dengan jari-jari 32 px.</summary>
        public static Sprite Rounded => _round != null ? _round : (_round = Keep(MakeRounded(RoundR * 2 + 4, RoundR)));
        public static Sprite Circle => _circle != null ? _circle : (_circle = Keep(MakeRing(128, 0f, 1f)));
        public static Sprite Ring => _ring != null ? _ring : (_ring = Keep(MakeRing(128, 0.74f, 1f)));
        public static Sprite RingThin => _ringThin != null ? _ringThin : (_ringThin = Keep(MakeRing(256, 0.9f, 1f)));

        /// <summary>Cincin sedang untuk progres tombol tengah (tebal ±7 % jari-jari).</summary>
        public static Sprite Arc => _arc != null ? _arc : (_arc = Keep(MakeRing(256, 0.86f, 1f)));

        /// <summary>Segitiga "putar" menghadap kanan.</summary>
        public static Sprite Play => _play != null ? _play : (_play = Keep(MakePlay(64)));
        public static Sprite Glow => _glow != null ? _glow : (_glow = Keep(MakeGlow(128)));
        public static Sprite Dot => _dot != null ? _dot : (_dot = Keep(MakeRing(32, 0f, 1f)));

        /// <summary>Titik berkilau: inti terang dengan pendar lembut (titik fitur AR).</summary>
        public static Sprite Spark => _spark != null ? _spark : (_spark = Keep(MakeSpark(64)));

        /// <summary>Gradasi vertikal: buram di atas, transparan di bawah.</summary>
        public static Sprite VFade => _vfade != null ? _vfade : (_vfade = Keep(MakeVFade(64)));

        /// <summary>Garis cahaya horizontal untuk garis pindai.</summary>
        public static Sprite HGlow => _hglow != null ? _hglow : (_hglow = Keep(MakeHGlow(256, 32)));

        /// <summary>Sprite tidak ikut dibuang saat scene berganti (Resources.UnloadUnusedAssets).</summary>
        static Sprite Keep(Sprite s)
        {
            s.hideFlags = HideFlags.DontSave;
            return s;
        }

        public static float RadiusMultiplier(float radius) => RoundR / Mathf.Max(1f, radius);

        static Texture2D Tex(int w, int h)
        {
            var t = new Texture2D(w, h, TextureFormat.RGBA32, false) { wrapMode = TextureWrapMode.Clamp, filterMode = FilterMode.Bilinear };
            t.hideFlags = HideFlags.DontSave;
            return t;
        }

        static Sprite MakeRounded(int size, int r)
        {
            var t = Tex(size, size);
            var px = new Color32[size * size];
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
            {
                float cx = Mathf.Clamp(x + 0.5f, r, size - r), cy = Mathf.Clamp(y + 0.5f, r, size - r);
                var d = Vector2.Distance(new Vector2(x + 0.5f, y + 0.5f), new Vector2(cx, cy));
                var a = Mathf.Clamp01(r - d + 0.5f);
                px[y * size + x] = new Color32(255, 255, 255, (byte)(a * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100, 0, SpriteMeshType.FullRect, new Vector4(r, r, r, r));
        }

        /// <summary>Cincin dengan jari-jari dalam/luar relatif (0..1). inner 0 = lingkaran penuh.</summary>
        static Sprite MakeRing(int size, float inner, float outer)
        {
            var t = Tex(size, size);
            var px = new Color32[size * size];
            float half = size / 2f, ro = outer * half - 0.5f, ri = inner * half;
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
            {
                var d = Vector2.Distance(new Vector2(x + 0.5f, y + 0.5f), new Vector2(half, half));
                var a = Mathf.Clamp01(ro - d + 0.5f) * (inner <= 0 ? 1f : Mathf.Clamp01(d - ri + 0.5f));
                px[y * size + x] = new Color32(255, 255, 255, (byte)(a * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100);
        }

        static Sprite MakePlay(int size)
        {
            var t = Tex(size, size);
            var px = new Color32[size * size];
            Vector2 a = new Vector2(0.26f, 0.14f) * size, b = new Vector2(0.26f, 0.86f) * size, c = new Vector2(0.9f, 0.5f) * size;
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
            {
                var p = new Vector2(x + 0.5f, y + 0.5f);
                var d = Mathf.Min(Edge(p, a, b), Mathf.Min(Edge(p, b, c), Edge(p, c, a))); // > 0 = di dalam
                px[y * size + x] = new Color32(255, 255, 255, (byte)(Mathf.Clamp01(d + 0.5f) * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100);
        }

        /// <summary>Jarak bertanda titik p ke sisi a->b (positif di sisi kanan, yaitu bagian dalam segitiga searah jarum jam).</summary>
        static float Edge(Vector2 p, Vector2 a, Vector2 b)
        {
            var e = b - a;
            return (e.x * (p.y - a.y) - e.y * (p.x - a.x)) / -e.magnitude;
        }

        static Sprite MakeGlow(int size)
        {
            var t = Tex(size, size);
            var px = new Color32[size * size];
            var half = size / 2f;
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
            {
                var d = Vector2.Distance(new Vector2(x + 0.5f, y + 0.5f), new Vector2(half, half)) / half;
                var a = Mathf.Pow(Mathf.Clamp01(1f - d), 2.2f);
                px[y * size + x] = new Color32(255, 255, 255, (byte)(a * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100);
        }

        static Sprite MakeSpark(int size)
        {
            var t = Tex(size, size);
            var px = new Color32[size * size];
            var half = size / 2f;
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
            {
                var d = Vector2.Distance(new Vector2(x + 0.5f, y + 0.5f), new Vector2(half, half)) / half;
                var core = Mathf.Clamp01((0.3f - d) * 12f + 0.5f); // inti bulat bertepi halus
                var halo = 0.7f * Mathf.Pow(Mathf.Clamp01(1f - d), 2f);
                px[y * size + x] = new Color32(255, 255, 255, (byte)(Mathf.Max(core, halo) * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100);
        }

        static Sprite MakeVFade(int h)
        {
            var t = Tex(4, h);
            var px = new Color32[4 * h];
            for (var y = 0; y < h; y++)
            {
                var a = Mathf.SmoothStep(0f, 1f, y / (h - 1f)); // atas (y besar) buram
                for (var x = 0; x < 4; x++) px[y * 4 + x] = new Color32(255, 255, 255, (byte)(a * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, 4, h), new Vector2(0.5f, 0.5f), 100);
        }

        static Sprite MakeHGlow(int w, int h)
        {
            var t = Tex(w, h);
            var px = new Color32[w * h];
            for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++)
            {
                var fx = 1f - Mathf.Abs(x / (w - 1f) * 2f - 1f); // tengah terang, ujung pudar
                var fy = 1f - Mathf.Abs(y / (h - 1f) * 2f - 1f);
                var a = Mathf.Pow(fx, 0.6f) * Mathf.Pow(fy, 2.5f);
                px[y * w + x] = new Color32(255, 255, 255, (byte)(Mathf.Clamp01(a) * 255));
            }
            t.SetPixels32(px);
            t.Apply();
            return Sprite.Create(t, new Rect(0, 0, w, h), new Vector2(0.5f, 0.5f), 100);
        }
    }

    /// <summary>Pembantu membuat elemen UI (uGUI + TextMeshPro) lewat kode.</summary>
    public static class Ui
    {
        public static RectTransform Node(string name, Transform parent)
        {
            var go = new GameObject(name, typeof(RectTransform));
            go.layer = parent != null ? parent.gameObject.layer : 5;
            var r = (RectTransform)go.transform;
            r.SetParent(parent, false);
            return r;
        }

        public static RectTransform Place(this RectTransform r, Vector2 anchor, Vector2 pivot, Vector2 pos, Vector2 size)
        {
            r.anchorMin = r.anchorMax = anchor;
            r.pivot = pivot;
            r.anchoredPosition = pos;
            r.sizeDelta = size;
            return r;
        }

        public static RectTransform Fill(this RectTransform r, float left = 0, float top = 0, float right = 0, float bottom = 0)
        {
            r.anchorMin = Vector2.zero;
            r.anchorMax = Vector2.one;
            r.pivot = new Vector2(0.5f, 0.5f);
            r.offsetMin = new Vector2(left, bottom);
            r.offsetMax = new Vector2(-right, -top);
            return r;
        }

        public static Image Image(Transform parent, string name, Sprite sprite, Color color, float radius = 0)
        {
            var r = Node(name, parent);
            var img = r.gameObject.AddComponent<Image>();
            img.sprite = sprite;
            img.color = color;
            img.raycastTarget = false;
            if (sprite == Sprites.Rounded)
            {
                img.type = UnityEngine.UI.Image.Type.Sliced;
                img.pixelsPerUnitMultiplier = Sprites.RadiusMultiplier(radius);
            }
            return img;
        }

        public static Image Panel(Transform parent, string name, Color color, float radius) => Image(parent, name, Sprites.Rounded, color, radius);

        /// <summary>
        /// Wadah ber-layout dengan latar membulat sebagai anak yang diabaikan layout. Image sliced melaporkan
        /// tinggi minimum sebesar bordernya (64 unit), sehingga pil kecil menjadi terlalu tinggi bila latar dipasang langsung.
        /// </summary>
        public static (RectTransform node, Image bg) Pill(Transform parent, string name, Color color, float radius)
        {
            var node = Node(name, parent);
            var bg = Panel(node, "Bg", color, radius);
            bg.rectTransform.Fill();
            bg.gameObject.AddComponent<LayoutElement>().ignoreLayout = true;
            return (node, bg);
        }

        public static TextMeshProUGUI Text(Transform parent, string name, string text, float size, Color color,
            FontStyles style = FontStyles.Normal, TextAlignmentOptions align = TextAlignmentOptions.TopLeft)
        {
            var r = Node(name, parent);
            var t = r.gameObject.AddComponent<TextMeshProUGUI>();
            t.text = text;
            t.fontSize = size;
            t.color = color;
            t.fontStyle = style;
            t.alignment = align;
            t.raycastTarget = false;
            t.enableWordWrapping = true;
            t.overflowMode = TextOverflowModes.Ellipsis;
            return t;
        }

        public static VerticalLayoutGroup Column(GameObject go, float spacing, RectOffset pad = null,
            TextAnchor align = TextAnchor.UpperLeft, bool expandWidth = true)
        {
            var g = go.AddComponent<VerticalLayoutGroup>();
            g.spacing = spacing;
            g.padding = pad ?? new RectOffset();
            g.childAlignment = align;
            g.childControlWidth = true;
            g.childControlHeight = true;
            g.childForceExpandWidth = expandWidth;
            g.childForceExpandHeight = false;
            return g;
        }

        public static HorizontalLayoutGroup Row(GameObject go, float spacing, RectOffset pad = null, TextAnchor align = TextAnchor.MiddleLeft)
        {
            var g = go.AddComponent<HorizontalLayoutGroup>();
            g.spacing = spacing;
            g.padding = pad ?? new RectOffset();
            g.childAlignment = align;
            g.childControlWidth = true;
            g.childControlHeight = true;
            g.childForceExpandWidth = false;
            g.childForceExpandHeight = false;
            return g;
        }

        public static LayoutElement Size(Component c, float w = -1, float h = -1, float flexW = -1, float minH = -1)
        {
            if (!c.TryGetComponent<LayoutElement>(out var le)) le = c.gameObject.AddComponent<LayoutElement>();
            if (w >= 0) le.preferredWidth = le.minWidth = w;
            if (h >= 0) le.preferredHeight = le.minHeight = h;
            if (flexW >= 0) le.flexibleWidth = flexW;
            if (minH >= 0) le.minHeight = minH;
            return le;
        }

        public static ContentSizeFitter FitHeight(GameObject go, bool width = false)
        {
            var f = go.AddComponent<ContentSizeFitter>();
            f.verticalFit = ContentSizeFitter.FitMode.PreferredSize;
            if (width) f.horizontalFit = ContentSizeFitter.FitMode.PreferredSize;
            return f;
        }

        /// <summary>Tombol dengan latar membulat dan teks di tengah.</summary>
        public static Button Button(Transform parent, string name, string label, Color bg, Color fg, float radius, float fontSize = 14,
            System.Action onClick = null)
        {
            var img = Panel(parent, name, bg, radius);
            img.raycastTarget = true;
            var b = img.gameObject.AddComponent<Button>();
            var colors = b.colors;
            colors.highlightedColor = Color.white;
            colors.pressedColor = new Color(0.82f, 0.82f, 0.82f);
            colors.fadeDuration = 0.08f;
            b.colors = colors;
            var t = Text(img.transform, "Label", label, fontSize, fg, FontStyles.Bold, TextAlignmentOptions.Center);
            t.rectTransform.Fill(8, 0, 8, 0);
            t.enableWordWrapping = false;
            if (onClick != null) b.onClick.AddListener(() => onClick());
            return b;
        }

        /// <summary>
        /// Kanvas anak: elemen yang berubah tiap frame (animasi) atau bergerak dipisah dari kanvas utama, sehingga
        /// perubahan itu tidak memaksa seluruh HUD dibangun ulang tiap frame (lebih ringan di HP).
        /// </summary>
        public static Canvas SubCanvas(GameObject go, bool interactive = false)
        {
            var c = go.AddComponent<Canvas>();
            if (interactive) go.AddComponent<GraphicRaycaster>();
            return c;
        }

        /// <summary>Tanda silang dari dua garis (tanpa font ikon).</summary>
        public static RectTransform Cross(Transform parent, float size, Color color, float thickness = 3f)
        {
            var root = Node("Cross", parent);
            root.sizeDelta = new Vector2(size, size);
            for (var i = 0; i < 2; i++)
            {
                var bar = Image(root, "Bar" + i, Sprites.Rounded, color, thickness / 2f);
                bar.rectTransform.Place(new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f), Vector2.zero, new Vector2(size, thickness));
                bar.rectTransform.localRotation = Quaternion.Euler(0, 0, i == 0 ? 45 : -45);
            }
            return root;
        }

        /// <summary>Panah kiri sederhana dari dua garis (tanpa font ikon).</summary>
        public static RectTransform Chevron(Transform parent, float size, Color color, float thickness = 3f)
        {
            var root = Node("Chevron", parent);
            root.sizeDelta = new Vector2(size, size);
            for (var i = 0; i < 2; i++)
            {
                var bar = Image(root, "Bar" + i, Sprites.Rounded, color, thickness / 2f);
                var r = bar.rectTransform;
                r.Place(new Vector2(0.5f, 0.5f), new Vector2(0f, 0.5f), new Vector2(-size * 0.18f, 0), new Vector2(size * 0.52f, thickness));
                r.localRotation = Quaternion.Euler(0, 0, i == 0 ? 42 : -42);
            }
            return root;
        }

        /// <summary>Hapus semua anak (dipakai saat isi daftar dibangun ulang).</summary>
        public static void Clear(Transform t)
        {
            var kids = new List<GameObject>();
            foreach (Transform c in t) kids.Add(c.gameObject);
            foreach (var k in kids)
            {
                if (Application.isPlaying) Object.Destroy(k);
                else Object.DestroyImmediate(k);
            }
        }

        public static float EaseOutBack(float t)
        {
            const float c1 = 1.70158f, c3 = c1 + 1f;
            t = Mathf.Clamp01(t) - 1f;
            return 1f + c3 * t * t * t + c1 * t * t;
        }

        public static float EaseOutCubic(float t)
        {
            t = 1f - Mathf.Clamp01(t);
            return 1f - t * t * t;
        }
    }
}
