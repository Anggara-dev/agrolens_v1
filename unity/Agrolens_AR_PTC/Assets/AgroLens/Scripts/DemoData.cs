// Contoh hasil untuk mode demo (Unity Editor / build tanpa Flutter) dan pratinjau tampilan.
// Teks mengikuti keluaran validateWithSensors() di lib/ml/sensor_validation.dart.
namespace AgroLens.AR
{
    public static class DemoData
    {
        public static SensorMsg Sensor() => new SensorMsg { temp = 36.2f, hum = 93, soil = 32, ph = 6.1f, live = true, time = "10.42" };

        public static ResultMsg[] Results() => new[]
        {
            new ResultMsg
            {
                id = "demo-1", label = "Blight", title = "Hawar Daun Bakteri", status = "terindikasi", term = "indikasi", risk = "tinggi", level = "tinggi",
                color = "#FB8C00", score = 0.87f, u = 0.5f, v = 0.52f, saved = true,
                advice = new[]
                {
                    "Kurangi pupuk nitrogen dan hindari pemupukan saat gejala menyebar.",
                    "Keringkan petakan berkala dan jangan alirkan air dari petak sakit ke petak sehat.",
                    "Periksa rumpun di sekitarnya selama cuaca lembap; penyakit mudah menyebar.",
                },
                check = new ValidationMsg
                {
                    v = "didukung", h = "Didukung sensor", s = "Kondisi lahan mendukung Hawar Daun Bakteri, sesuai hasil kamera.",
                    c = new[]
                    {
                        new CheckMsg { s = "Suhu udara", v = "29,4 °C (rata-rata 24 jam)", k = "mendukung", t = "Suhu sesuai untuk Hawar Daun Bakteri (faktor suhu 0,93; optimum ±31 °C)." },
                        new CheckMsg { s = "Kelembapan udara", v = "93 % (rata-rata 24 jam, 14,5 jam ≥ 90 %)", k = "mendukung", t = "Udara sangat lembap (≥ 90 %): daun lama basah, jamur dan bakteri mudah menginfeksi." },
                        new CheckMsg { s = "Kelembapan tanah", v = "68 %", k = "normal", t = "Kelembapan tanah tidak menjadi faktor pendukung Hawar Daun Bakteri." },
                        new CheckMsg { s = "pH tanah", v = "6,1", k = "normal", t = "pH dalam rentang acuan 5,5–7,0." },
                    },
                    o = new[]
                    {
                        new AltMsg { l = "Brown Spot", sc = 0.39f, v = "didukung", h = "Didukung sensor", s = "Kondisi lahan mendukung Bercak Cokelat, sesuai hasil kamera." },
                    },
                },
            },
            new ResultMsg
            {
                id = "demo-2", label = "Healthy", title = "Padi Sehat", status = "sehat", term = "tampak sehat", risk = "rendah", level = "tinggi",
                color = "#43A047", score = 0.91f, u = 0.32f, v = 0.6f, saved = true,
                advice = new[]
                {
                    "Jaga lahan tetap tergenang dangkal agar tanaman tidak kekurangan air saat cuaca panas.",
                    "Airi lahan sampai tergenang dangkal (±3–5 cm).",
                    "Lanjutkan pemantauan rutin dan scan ulang besok.",
                },
                check = new ValidationMsg
                {
                    v = "sesuai", h = "Sesuai data sensor",
                    s = "Kondisi lahan tidak mendukung penyakit, sesuai hasil kamera yang menunjukkan tanaman sehat.",
                    c = new[]
                    {
                        new CheckMsg { s = "Kelembapan udara", v = "61 % (saat scan)", k = "tidakMendukung", t = "Kelembapan di bawah 90 %: daun jarang basah, kurang mendukung infeksi." },
                        new CheckMsg { s = "Suhu udara", v = "36,2 °C (saat scan)", k = "normal", t = "Dipakai untuk menilai penyakit yang cocok dengan suhu ini." },
                        new CheckMsg { s = "pH tanah", v = "6,1", k = "normal", t = "pH dalam rentang acuan 5,5–7,0." },
                    },
                    y = 58,
                    p = new[]
                    {
                        "Suhu tinggi 36,2 °C (≥ 35 °C): cekaman panas mempercepat daun menua; saat berbunga dapat membuat gabah hampa.",
                        "Tanah kering (32 %): kekurangan air membuat daun menguning dan menggulung.",
                    },
                },
            },
            new ResultMsg
            {
                id = "demo-3", label = "Brown Spot", title = "Bercak Cokelat", status = "waspada", term = "dugaan", risk = "sedang", level = "sedang",
                color = "#8D6E63", score = 0.64f, u = 0.68f, v = 0.47f, saved = true,
                advice = new[]
                {
                    "Berikan pupuk berimbang (N, P, K) dan tambahkan kalium bila tanah kurang subur.",
                    "Airi lahan sampai tergenang dangkal (±3–5 cm).",
                },
                check = new ValidationMsg
                {
                    v = "sebagian", h = "Sebagian didukung sensor", s = "Sebagian kondisi lahan mendukung Bercak Cokelat.",
                    c = new[]
                    {
                        new CheckMsg { s = "Suhu udara", v = "33,0 °C (saat scan)", k = "tidakMendukung", t = "Suhu kurang sesuai untuk Bercak Cokelat (faktor suhu 0,45; optimum ±25 °C)." },
                        new CheckMsg { s = "Kelembapan udara", v = "78 % (saat scan)", k = "tidakMendukung", t = "Kelembapan di bawah 90 %: daun jarang basah, kurang mendukung infeksi." },
                        new CheckMsg { s = "Kelembapan tanah", v = "32 %", k = "mendukung", t = "Tanah kering: tanaman yang kekurangan air lebih rentan bercak cokelat." },
                    },
                },
            },
        };

        /// <summary>Kotak deteksi palsu di sekitar titik (u, v), koordinat 0..1.</summary>
        public static BoxMsg BoxAround(ResultMsg r, float jitter)
        {
            const float w = 0.34f, h = 0.2f;
            return new BoxMsg
            {
                label = r.label,
                conf = r.score,
                x1 = r.u - w / 2 + jitter, y1 = r.v - h / 2 - jitter, x2 = r.u + w / 2 + jitter, y2 = r.v + h / 2 - jitter,
            };
        }
    }
}
