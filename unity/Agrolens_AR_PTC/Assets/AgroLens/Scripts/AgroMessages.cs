// Format pesan JSON antara aplikasi Flutter (AgroLens) dan tampilan Scan AR Unity.
// Diagnosis tetap dibuat di Flutter (YOLO26n + MobileNetV3 + Plant Health Model + validasi sensor);
// Unity hanya menampilkan kamera AR, HUD scan, label 3D, dan lembar detail (FR-36: AR hanya visualisasi).
//
// Flutter -> Unity : sendToUnity('AgroBridge', 'OnFlutterMessage', json)   (paket flutter_embed_unity)
// Unity -> Flutter : SendToFlutter.Send(json), lewat AgroBridge.Send
// Rincian lengkap ada di docs/UNITY_SCAN_AR.md.
using System;

namespace AgroLens.AR
{
    [Serializable]
    public class Envelope
    {
        public string type;
    }

    /// <summary>Flutter -> Unity: bahasa tampilan, "id" | "en" (Loc.SetLang).</summary>
    [Serializable]
    public class LangMsg
    {
        public string type = "lang";
        public string lang = "id";
    }

    /// <summary>Flutter -> Unity: bacaan sensor IoT terbaru. Nilai &lt; -900 = sensor tidak tersedia.</summary>
    [Serializable]
    public class SensorMsg
    {
        public string type = "sensor";
        public float temp = -999, hum = -999, soil = -999, ph = -999;
        public bool live; // true = data terkini dari ESP32, false = data terakhir tersimpan
        public string time; // waktu pembacaan, mis. "10.42"

        public static bool Has(float v) => v > -900;
    }

    /// <summary>Kotak deteksi YOLO, koordinat 0..1 terhadap gambar tegak yang dikirim Unity.</summary>
    [Serializable]
    public class BoxMsg
    {
        public float x1, y1, x2, y2, conf;
        public string label;
    }

    /// <summary>Flutter -> Unity: hasil analisis satu frame (sebelum tervalidasi).</summary>
    [Serializable]
    public class FrameResultMsg
    {
        public string type = "frame_result";
        public int seq;
        public BoxMsg[] boxes = new BoxMsg[0];
        public float progress; // 0..1 menuju hasil stabil (±1,5 detik)
        public string stage = "idle"; // idle | detect | classify | validate
        public string hint; // teks bantuan, mis. "Dekatkan kamera ke daun"
    }

    [Serializable]
    public class CheckMsg
    {
        public string s, v, k, t; // sensor, nilai, keadaan (mendukung | tidakMendukung | normal | catatan | tidakAda), teks
    }

    /// <summary>Kemungkinan penyakit lain dari kamera beserta hasil validasi sensornya (AltDiagnosis.toJson()).</summary>
    [Serializable]
    public class AltMsg
    {
        public string l; // label: Blast | Blight | Brown Spot | Tungro
        public float sc; // skor kamera 0..1
        public string v, h, s; // verdict, headline, summary
    }

    /// <summary>Sama dengan SensorValidation.toJson() di lib/ml/sensor_validation.dart.</summary>
    [Serializable]
    public class ValidationMsg
    {
        public string v, h, s; // verdict, headline, summary
        public CheckMsg[] c = new CheckMsg[0];
        public int y; // % area kuning (0 = tidak menguning)
        public string[] p = new string[0]; // kemungkinan penyebab daun menguning
        public string[] a = new string[0]; // saran dari sensor
        public AltMsg[] o = new AltMsg[0]; // kemungkinan penyakit lain

        public bool Yellowing => p != null && p.Length > 0;
    }

    /// <summary>Flutter -> Unity: hasil tervalidasi untuk ditempel sebagai label AR.</summary>
    [Serializable]
    public class ResultMsg
    {
        public string type = "validated";
        public string id; // id pemeriksaan (sama dengan Riwayat)
        public float u = 0.5f, v = 0.5f; // titik tanaman (0..1) pada gambar tegak
        public int seq; // nomor frame yang menghasilkan validasi (posisi kamera saat frame itu diambil)
        public float bx1 = -1, by1 = -1, bx2 = -1, by2 = -1; // kotak objek (0..1); -1 = tidak ada

        public bool HasBox => bx1 >= 0 && by1 >= 0 && bx2 > bx1 && by2 > by1;
        public string label; // Blast | Blight | Brown Spot | Healthy | Tungro
        public string title; // mis. "Hawar Daun Bakteri"
        public string status; // terindikasi | sehat | waspada | tidak_pasti
        public string term; // PHM v5: indikasi | dugaan | tampak sehat | belum dapat dipastikan (kosong = pesan lama)
        public string risk; // PHM v5: rendah | sedang | tinggi | tidak_dapat_dinilai
        public string riskWhy; // alasan tingkat risiko (dasar keyakinan + faktor pendukung); kosong = tidak ada
        public string level; // tinggi | sedang | rendah
        public string color; // warna kelas, mis. "#FB8C00"
        public float score; // keyakinan Plant Health Model 0..1
        public string[] advice = new string[0]; // saran PHM + sensor (sudah digabung)
        public ValidationMsg check; // validasi sensor IoT
        public bool saved; // sudah tersimpan ke Riwayat
    }

    /// <summary>Unity -> Flutter: peristiwa dari tampilan AR.</summary>
    [Serializable]
    public class OutMsg
    {
        public string type; // ready | placed | detail | ask | clear | close | tracking
        public string id;
        public string text;
        public string method; // cara label ditempel: plane | point | depth | instant
        public float distance;
    }

    /// <summary>Unity -> Flutter: gambar kamera (JPEG base64, sudah tegak) untuk dianalisis model.</summary>
    [Serializable]
    public class FrameOutMsg
    {
        public string type = "frame";
        public int seq, w, h;
        public long t; // waktu (ms)
        public string jpg;

        // bagian gambar (0..1, y dari atas) yang tampak di layar: latar kamera AR memenuhi layar dan memotong
        // sisi gambar yang berlebih. Flutter hanya memakai deteksi yang pusatnya di bagian ini.
        public float vx1, vy1, vx2 = 1, vy2 = 1;

        // kecepatan gerak gambar (derajat/detik: putar + geser kamera) saat frame diambil, dari pelacakan AR.
        // Flutter tidak menganalisis frame saat HP bergerak cepat (gambar buram karena gerak).
        public float motion;
    }
}
