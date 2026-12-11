# Revisi AgroLens v1.3.0: Kesesuaian dengan SRS

Revisi ini menindaklanjuti dokumen *Evaluasi Kesesuaian AgroLens terhadap SRS* (31 Okt 2026). Semua temuan di luar **sensor IoT** dan **Augmented Reality (AR)** sudah diperbaiki. Sensor dan AR **sengaja tidak diubah** karena keduanya belum dipasang dan belum menjadi bagian implementasi tahap ini.

> **Pembaruan setelah revisi ini:** sensor IoT dan AR sudah dikembangkan pada tahap berikutnya, yaitu firmware ESP32 yang mengirim data ke Firebase, sensor IoT sebagai faktor lingkungan dalam Plant Health Model v5 (`lib/ml/plant_health_model.dart`), Scan AR berbasis ARCore ([`SCAN_AR.md`](SCAN_AR.md)), dan tampilan Scan AR versi Unity ([`UNITY_SCAN_AR.md`](UNITY_SCAN_AR.md)). Bagian 2 di bawah hanya menjelaskan batas revisi v1.3.0. Kondisi terkini ada di [`README.md`](../README.md).

## 1. Ringkasan perubahan

| Area | Sebelum | Sesudah | SRS |
|---|---|---|---|
| Lupa kata sandi (Android) | Tautan pemulihan Firebase | Kode verifikasi 6 digit lewat email. Kode diperiksa server, berlaku 10 menit, sekali pakai, maksimal 5 kali salah, kirim ulang setelah 60 detik, paling banyak 5 kode per email dalam 24 jam. Lalu kata sandi baru minimal 8 karakter dengan angka dan simbol. | FR-05, FR-06, FR-07, FR-08, NFR-11 |
| Data lahan | "Wajo, Sulawesi Selatan", "2 ha", dan tanggal tanam ditulis langsung di kode | Entitas **Lahan**: nama, luas, lokasi, deskripsi, tanggal tanam. Disimpan lokal dan di cloud, dipakai di Utama dan Monitor. | ERD Lahan, §4.6 no. 4 |
| Riwayat | Skor keyakinan tidak disimpan. Versi model berupa konstanta manual. | **Skor_Keyakinan** dan level disimpan dan tampil di detail Riwayat. Versi model dibaca dari `model_info.json`. Hasil mode cadangan dicatat sebagai "Analisis warna (cadangan, tanpa model AI)". | FR-46, NFR-17, ERD Pemeriksaan |
| Sinkron cloud | Setiap perubahan menulis ulang seluruh riwayat, notifikasi, dan chat, sehingga data perangkat lain bisa tertimpa | Hanya item yang berubah yang dikirim; item yang dihapus dikirim sebagai `null`. | NFR-15 |
| Preferensi notifikasi | 3 dari 4 sakelar tidak berfungsi | "Peringatan penyakit" (sebelumnya "Peringatan hama"; model mendeteksi penyakit, bukan hama) mengatur notifikasi hasil Scan. "Jadwal panen" memberi pengingat 14 hari, 7 hari, dan saat panen dari tanggal tanam lahan. "Pengingat scan harian" muncul sekali sehari bila belum ada pemeriksaan. | FR-48, FR-51 |
| Scan | Kamera baru menyala setelah model AI selesai dimuat (1–15 detik, layar diam) | Kamera langsung tampil. Model dimuat bersamaan dengan pesan "Menyiapkan model AI dan kamera…". Deteksi dan batas 60 detik dimulai setelah model siap. | FR-20, FR-24 |
| Ask AgroLens | Header menampilkan konteks palsu ("Kesehatan 87 %, fase pemasakan") saat belum ada scan, dan selalu menulis "data sensor terkini" | "Belum ada hasil scan" bila memang belum ada. Status data sensor sesuai kenyataan. "hama" diganti "gangguan" karena model mendeteksi penyakit. | NFR-09, NFR-20 |
| Teks bantuan | FAQ menyebut "analisis warna (heuristik)" dan "disimpan lokal di perangkat ini" | Menjelaskan YOLO26n + MobileNetV3, akurasi uji lapangan, dan sinkron ke Firebase. | NFR-20 |
| Login dan registrasi | Label "Email / No. Ponsel" walau Android hanya menerima email. Syarat sandi registrasi lebih longgar. | Label "Email". Syarat sandi sama di registrasi, sandi baru, dan server. | FR-02, FR-07, FR-08 |
| Ukuran APK | Model v1 (9,8 MB) dan w8a32 (2,8 MB) yang tidak dipakai ikut dibundel | Hanya `agrolens_yolo26n_v2.tflite` yang ikut APK. File lain tetap ada di folder, tidak dihapus. | NFR-22 |
| Tentang AgroLens | v1.2.0 | v1.3.0 beserta versi model yang dimuat | FR-49, NFR-17 |
| Evaluasi model | Tidak ada di repositori | [`docs/evaluasi_model.md`](evaluasi_model.md): precision, recall, F1, dan mAP per kelas, serta kecepatan di HP | NFR-03, NFR-04 |

## 2. Yang tidak diubah pada revisi v1.3.0 (sensor dan AR)

Pada revisi v1.3.0, bagian-bagian berikut dibiarkan seperti semula sesuai arahan dan tidak dianggap sebagai ketidaksesuaian revisi ini. Sebagian sudah diperbarui pada tahap berikutnya (lihat catatan di atas):

- **Sensor IoT:**
  - Snapshot sensor di Riwayat.
  - Status Perangkat IoT (sakelar).
  - Gauge Monitor dan indikator kadar air/kualitas tanah.
  - Data sensor pada PHM (pH dan kelembapan tanah; suhu dan kelembapan udara belum dipakai).
  - Perlakuan data sensor offline.
  - Notifikasi parameter sensor (FR-50).
  - Kepemilikan perangkat dan `devices/` di aturan database.
  - Firmware ESP32.
  - FAQ dan teks di halaman Perangkat IoT.
- **AR:** overlay kotak deteksi dan panel hasil di layar Scan, termasuk teks "Fase … · HST · sawah 2 ha", panel Kematangan, dan kotak dekoratif mode cadangan.
  - HST pada overlay otomatis mengikuti tanggal tanam lahan bila sudah diisi, karena nilainya diambil dari `app.daysSincePlanting`. Kode overlay sendiri tidak diubah.

## 3. Daftar file

**Baru**
- `firmware/functions/index.js`, `firmware/functions/reset_logic.js`, `firmware/functions/package.json`, `firmware/functions/test/reset_logic.test.js`: server pemulihan kata sandi.
- `lib/password_reset_service.dart`, `lib/reset_http_io.dart`, `lib/reset_http_stub.dart`: klien pemulihan kata sandi.
- `lib/password_policy.dart`: syarat kata sandi FR-07.
- `lib/land.dart`: entitas Lahan.
- `lib/sync_diff.dart`: sinkron per item.
- `test/password_policy_test.dart`, `test/password_reset_reply_test.dart`, `test/land_test.dart`, `test/sync_diff_test.dart`, `test/scan_record_test.dart`.
- `docs/evaluasi_model.md` dan dokumen ini.

**Diubah**
- `lib/screens/auth.dart`: lupa sandi, verifikasi kode, sandi baru, label login, syarat sandi registrasi.
- `lib/state.dart`: lahan, sinkron per item, skor keyakinan, pengingat, preferensi "Peringatan penyakit".
- `lib/data.dart`: `conf` pada ScanResult, `activeModelVersion`, `kFallbackModel`.
- `lib/cloud.dart`: `UserStore.push`.
- `lib/screens/scan.dart`: kamera dan model dimuat bersamaan, versi model, skor keyakinan, label mode cadangan. **Kode overlay AR tidak disentuh.**
- `lib/screens/pages.dart`: halaman Data Lahan dan Tambah/Ubah Lahan, 2 entri FAQ.
- `lib/screens/home.dart`: lokasi dari lahan.
- `lib/screens/monitor.dart`: judul dan luas lahan serta bar panen dari lahan. **Bagian sensor tidak disentuh.**
- `lib/screens/account.dart`: menu Data Lahan, versi.
- `lib/screens/history.dart`: skor keyakinan.
- `lib/screens/chat.dart`: header konteks.
- `lib/nlp/nlp_chat_service.dart`: versi model dan level.
- `database.rules.json`: `users/$uid/lands`, `activeLand`, `passwordResets`.
- `firebase.json`: konfigurasi functions.
- `pubspec.yaml`: versi 1.3.0+2, aset YOLO.
- `README.md`, `docs/firebase.md`.

## 4. Hasil pengujian

| Pengujian | Hasil | Keterangan |
|---|---|---|
| Logika server pemulihan kata sandi (`cd firmware/functions && npm test`) | **15/15 lulus** | Dijalankan ulang 11 Des 2026 (Node 24). Mencakup kode 6 digit tersimpan sebagai hash, jeda kirim ulang 60 detik, batas 5 kode per 24 jam, sekali pakai, 5 kali salah, kedaluwarsa, token sekali pakai, syarat sandi, dan pesan Bahasa Indonesia. Hitungan percobaan dan token diperbarui lewat transaksi database, jadi permintaan bersamaan tidak bisa melewati batas. |
| Sintaks seluruh file Dart (64 file `lib/` dan `test/`) | **Lulus** | Kurung, string, dan interpolasi seimbang di semua file. |
| Seluruh unit dan widget test Dart (`flutter test`) | **473 test lulus** | Dijalankan ulang pada November 2026 (Flutter 3.47.4), sudah termasuk test validasi sensor, kemungkinan penyakit lain, dan lembar detail. Saat revisi v1.3.0 dibuat, Flutter SDK belum tersedia sehingga test baru dijalankan kemudian. |
| Uji Model (golden) dan Benchmark di HP | 10/10 (sebelum revisi) | Revisi tidak mengubah `lib/ml/` maupun model. Jalankan ulang Uji Model untuk konfirmasi. |

**Uji manual di HP setelah `flutter run --release`:**

1. **Daftar akun** dengan sandi `padisawah`. Harus ditolak: "Kata sandi harus mengandung angka dan simbol". Dengan `Padi2026!` harus berhasil.
2. **Lupa kata sandi**, setelah functions di-deploy (langkah 5.3):
   - Email yang tidak terdaftar menampilkan "Email belum terdaftar.".
   - Email terdaftar mengirim kode ke inbox.
   - Kode salah menampilkan "Kode salah, coba lagi. Sisa 4 percobaan.".
   - Tombol "Kirim ulang kode" aktif setelah 60 detik.
   - Kode benar membuka halaman Kata Sandi Baru. Simpan, lalu masuk dengan sandi baru.
   - Bila setelah kode benar pengguna kembali ke halaman Verifikasi Kode dan memasukkan kode yang sama, muncul "Kode ini sudah digunakan. Minta kode baru." (kode hanya berlaku sekali).
3. **Lupa kata sandi sebelum functions di-deploy:** muncul dialog "Layanan kode belum aktif", lalu tawaran tautan pemulihan Firebase.
4. **Akun → Data Lahan:**
   - Tambah "Sawah Utara", 2 ha, Wajo, tanggal tanam. Utama menampilkan lokasinya; Monitor menampilkan nama, luas, dan bar hari menuju panen.
   - Logout lalu login lagi: data lahan tetap ada (dari cloud).
5. **Scan:** kamera langsung tampil dengan pesan "Menyiapkan model AI dan kamera…". Setelah tervalidasi, buka Riwayat. Detail menampilkan "Skor keyakinan (tinggi/sedang/rendah)" dan versi `yolo26n_v2 + mobilenetv3_v1 · PHM v4`.
6. **Notifikasi:** matikan "Peringatan penyakit", lalu Scan daun sakit. Tidak ada notifikasi "Perlu Perhatian". Nyalakan "Pengingat scan harian" pada hari tanpa pemeriksaan (setelah pukul 07.00). Muncul satu pengingat.
7. **Ask AgroLens** dari Utama pada akun baru tanpa riwayat: header "Belum ada hasil scan".

## 5. Menjalankan project

### 5.1 Berkas rahasia yang perlu disalin

Zip ini **tidak berisi** `android/app/google-services.json`, `lib/firebase_options.dart`, dan `android/local.properties`, karena ketiganya dikecualikan saat mengemas. Salin ketiganya dari project lama ke lokasi yang sama sebelum build. Folder `*/flutter/ephemeral/` juga tidak disertakan karena dibuat ulang otomatis oleh `flutter pub get`.

### 5.2 Aplikasi

```bash
flutter clean
flutter pub get
flutter test
flutter run --release
```

### 5.3 Aturan database dan Cloud Functions (kode 6 digit)

1. Firebase Console → **Upgrade ke paket Blaze**. Cloud Functions mewajibkan paket ini; pemakaian kecil tetap dalam kuota gratis.
2. Buat **App Password** Gmail untuk akun pengirim: Akun Google → Keamanan → Verifikasi 2 langkah → Sandi aplikasi.
3. Dari folder project:
   ```bash
   npm install -g firebase-tools
   firebase login
   cd firmware/functions
   npm install
   npm test
   cd ../..
   firebase functions:secrets:set SMTP_USER
   firebase functions:secrets:set SMTP_PASS
   firebase deploy --only database,functions
   ```
   Isi `SMTP_USER` dengan alamat Gmail pengirim, dan `SMTP_PASS` dengan App Password 16 karakter.
4. Fungsi aktif di `https://asia-southeast2-agrolens-a2723.cloudfunctions.net/passwordReset`. Aplikasi memanggilnya otomatis; tidak ada pengaturan tambahan di aplikasi.

Bila functions belum di-deploy, aplikasi tetap berjalan, dan "Lupa Kata Sandi" menawarkan tautan pemulihan Firebase.

### 5.4 Uji model (opsional)

Di aplikasi AgroLens buka **Akun → Model AI**, lalu tekan **Uji Model AI** (harus 10/10 cocok dengan Colab) dan **Benchmark Model AI** (±2–4 menit).
