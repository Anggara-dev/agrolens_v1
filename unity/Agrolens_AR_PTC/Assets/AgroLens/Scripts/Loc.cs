// Bahasa tampilan Scan AR (Indonesia / English), mengikuti pilihan di aplikasi Flutter (Akun > Pengaturan > Bahasa).
// Flutter mengirim {"type":"lang","lang":"en"|"id"} saat Unity siap dan setiap bahasa diganti (AgroBridge).
// Teks ditulis berpasangan: Loc.T("teks Indonesia", "English text"). Bawaan: Indonesia.
// Teks yang dibuat Flutter (judul, saran, hasil validasi sensor) sudah datang dalam bahasa yang dipilih.
using System;

namespace AgroLens.AR
{
    public static class Loc
    {
        public static bool En { get; private set; }

        /// <summary>Dipanggil setelah bahasa berganti; HUD, label 3D, dan lembar detail menulis ulang teksnya.</summary>
        public static event Action Changed;

        public static string T(string id, string en) => En ? en : id;

        public static void SetLang(string code)
        {
            var en = code == "en";
            if (en == En) return;
            En = en;
            Changed?.Invoke();
        }

        /// <summary>Angka desimal: koma untuk Indonesia, titik untuk English.</summary>
        public static string Dec(string s) => En || s == null ? s : s.Replace('.', ',');
    }
}
