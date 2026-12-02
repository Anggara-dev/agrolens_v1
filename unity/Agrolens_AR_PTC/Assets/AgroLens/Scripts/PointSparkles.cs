// Titik fitur ARCore yang tampak di tanaman, digambar sebagai titik kecil berkilau di atas gambar kamera.
// Memberi tanda bahwa AR sedang "membaca" permukaan daun (kedalaman untuk menempel label) tanpa model 3D.
//
// Ringan: satu Graphic (satu mesh, satu draw call, tanpa shader tambahan) di kanvas anak sendiri, paling banyak
// MaxPoints titik. Mesh hanya dibangun ulang saat ada titik yang tampil.
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.UI;

namespace AgroLens.AR
{
    [ExecuteAlways] // pratinjau editor juga menggambar titik
    public class PointSparkles : MaskableGraphic
    {
        public const int MaxPoints = 90;

        readonly List<Vector3> _pts = new List<Vector3>(MaxPoints); // x, y = posisi (unit kanvas), z = ukuran
        readonly List<float> _alpha = new List<float>(MaxPoints);
        bool _empty = true;

        public override Texture mainTexture => Sprites.Spark.texture;

        /// <summary>Mulai daftar titik baru untuk frame ini.</summary>
        public void Begin()
        {
            _pts.Clear();
            _alpha.Clear();
        }

        public bool Full => _pts.Count >= MaxPoints;

        public void Add(Vector2 pos, float size, float alpha)
        {
            if (_pts.Count >= MaxPoints) return;
            _pts.Add(new Vector3(pos.x, pos.y, size));
            _alpha.Add(alpha);
        }

        /// <summary>Selesai: mesh dibangun ulang hanya bila ada titik (atau baru saja kosong).</summary>
        public void End()
        {
            var empty = _pts.Count == 0;
            if (empty && _empty) return;
            _empty = empty;
            SetVerticesDirty();
        }

        protected override void OnPopulateMesh(VertexHelper vh)
        {
            vh.Clear();
            var c = (Color32)color;
            for (var i = 0; i < _pts.Count; i++)
            {
                var p = _pts[i];
                var h = p.z * 0.5f;
                var col = new Color32(c.r, c.g, c.b, (byte)(c.a * Mathf.Clamp01(_alpha[i])));
                var start = vh.currentVertCount;
                vh.AddVert(new Vector3(p.x - h, p.y - h), col, new Vector2(0, 0));
                vh.AddVert(new Vector3(p.x - h, p.y + h), col, new Vector2(0, 1));
                vh.AddVert(new Vector3(p.x + h, p.y + h), col, new Vector2(1, 1));
                vh.AddVert(new Vector3(p.x + h, p.y - h), col, new Vector2(1, 0));
                vh.AddTriangle(start, start + 1, start + 2);
                vh.AddTriangle(start + 2, start + 3, start);
            }
        }
    }
}
