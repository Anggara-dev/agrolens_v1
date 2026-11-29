# AgroLens

**Sistem Cerdas Pemantauan dan Diagnosis Kesehatan Tanaman Padi Berbasis IoT, Computer Vision, dan Augmented Reality**

AgroLens adalah aplikasi mobile (Android) pendamping petani padi. Aplikasi ini menggabungkan data lingkungan dari sensor IoT (suhu udara, kelembapan udara, pH tanah, dan kelembapan tanah) dengan analisis visual dari kamera smartphone. Hasil analisis visual diolah oleh *Plant Health Model* bersama data sensor menjadi penilaian kesehatan tanaman, lalu ditampilkan pada layar kamera. AI Assistant (**Ask AgroLens**) membantu pengguna memahami hasilnya.

Alur penggunaan dibuat sesederhana mungkin: **Scan → Pahami → Pantau → Tindak**.
Alur sistem: **Kamera + Sensor → Analisis → Penilaian Kesehatan → Visualisasi → Rekomendasi**.

> Hasil analisis AgroLens adalah informasi pendukung dan **tidak menggantikan** pemeriksaan penyuluh atau ahli pertanian. AR hanya media visualisasi hasil analisis, bukan mekanisme diagnosis.

---

## Status Pengembangan

| Komponen | Status |
|---|---|
| Aplikasi mobile Flutter (seluruh layar pada SRS 4.6) | ✅ Selesai |
| Computer Vision on-device (YOLO26n + MobileNetV3, TFLite) | ✅ Terintegrasi |
| Plant Health Model (gabungan visual + sensor) | ✅ Terintegrasi |
| Cloud: Firebase Authentication dan Realtime Database | ✅ Terintegrasi |
| Monitoring sensor IoT dari Firebase | ✅ Data ESP32 tampil di aplikasi (live/offline, grafik riwayat) |
| Firmware ESP32 (`firmware/agrolens_esp32`) | ✅ Diuji pada alat: data terkirim ke `devices/agrolens-01`. Kalibrasi pH perlu dicek ulang |
| Augmented Reality berbasis ARCore | ✅ Mode **Scan AR**: label hasil menempel pada tanaman lewat Anchor ARCore (FR-33 – FR-36). HP tanpa ARCore memakai Scan 2D |
| Tampilan Scan AR versi Unity | 🟡 Proyek Unity ([`unity/Agrolens_AR_PTC`](unity/Agrolens_AR_PTC), AR Foundation + ARCore) selesai dan berjalan dalam mode demo: HUD pindai, label 3D, lembar detail, kemungkinan penyakit lain ([`docs/UNITY_SCAN_AR.md`](docs/UNITY_SCAN_AR.md)). Disematkan ke aplikasi lewat `flutter_embed_unity`: tombol **AR** membuka tampilan Unity bila `android/unityLibrary` ikut dibuild, dan Scan AR native bila tidak |
| AI Assistant (Ask AgroLens) | ✅ NLP on-device (Naive Bayes + pipeline Bahasa Indonesia, [`docs/nlp.md`](docs/nlp.md)); berjalan tanpa internet |
| Pemulihan kata sandi dengan kode 6 digit (FR-05 s.d. FR-08) | ✅ Cloud Functions [`functions/`](functions/) + halaman Verifikasi Kode & Kata Sandi Baru. Bila fungsi belum di-deploy, aplikasi menawarkan tautan pemulihan Firebase sebagai cadangan |
| Data Lahan (ERD entitas Lahan) | ✅ Akun → Data Lahan; dipakai di Utama, Monitor, dan pengingat jadwal panen |
| Dukungan iOS | ⛔ Di luar ruang lingkup tahap ini (SRS 1.2) |

Daftar perubahan revisi v1.3.0 terhadap SRS, hasil pengujian, dan cara menjalankan ada di [`docs/REVISI_SRS.md`](docs/REVISI_SRS.md). Evaluasi model (NFR-03) ada di [`docs/evaluasi_model.md`](docs/evaluasi_model.md).

Rincian lengkap ada pada bagian [Status Implementasi per Komponen](#status-implementasi-per-komponen) dan [Batasan Saat Ini](#batasan-saat-ini).

---

## Fitur Aplikasi

Nomor kebutuhan mengacu pada SRS versi terbaru.

| Fitur | Keterangan | Kebutuhan SRS |
|---|---|---|
| **Landing Page** | Logo, tagline "Lihat Kondisinya, Pahami Masalahnya, Jaga Padinya.", dan ilustrasi sawah. Tombol **"Mulai Sekarang »"** mengarahkan pengguna ke Login. | FR-03, NFR-07 |
| **Registrasi dan Login** | Daftar dengan nama lengkap, email, nomor telepon (opsional), kata sandi, dan konfirmasi kata sandi. Login dengan email atau akun Google, serta logout. Kata sandi dikelola Firebase Authentication (hash), tidak disimpan sebagai teks biasa. | FR-01, FR-02, FR-04, NFR-11 |
| **Lupa Kata Sandi** | Pengguna memasukkan email terdaftar, lalu menerima **kode verifikasi 6 digit** lewat email (Cloud Functions). Kode diperiksa server, berlaku 10 menit, sekali pakai, maksimal 5 kali salah, dan dapat dikirim ulang setelah 60 detik. Setelah itu pengguna membuat kata sandi baru (minimal 8 karakter, kombinasi angka dan simbol). Bila fungsi server belum di-deploy, aplikasi menawarkan tautan pemulihan Firebase sebagai cadangan. Mode web memakai alur kode demo. | FR-05 – FR-08 |
| **Home / Dashboard** | Sapaan, lokasi lahan, suhu dan waktu data terakhir, kartu **Ringkasan Kondisi Tanaman** (4 sensor: suhu udara, pH tanah, kelembapan tanah, kelembapan udara, masing-masing dengan bar dan status), kartu **Status Kesehatan Padi**, dan pintasan Ask AgroLens. Navigasi bawah: Utama, Monitor, Deteksi, Riwayat, Akun. | FR-09 – FR-12 |
| **Monitoring Sensor IoT** | Indikator olahan (kesehatan tanaman, kadar air, kualitas tanah), progres menuju panen, grafik **Perubahan Kesehatan** (M/B/T), grafik **Kondisi Lingkungan** (tab Suhu, Lembap Udara, Lembap Tanah, pH), dan kartu gauge tiap sensor beserta rentang ideal. Menampilkan waktu pembacaan dan peringatan bila data tidak tersedia. | FR-13 – FR-18, NFR-09 |
| **Scan Tanaman (real-time)** | Kamera belakang langsung aktif tanpa tombol ambil foto, preview, atau upload. Frame dianalisis otomatis di perangkat. Setelah tanaman terdeteksi, muncul penanda **MENGANALISIS** dan checklist tahapan. Hasil dinyatakan valid bila stabil sekitar 1,5 detik. | FR-19 – FR-24, NFR-04, NFR-06 |
| **Computer Vision dan Plant Health Model** | YOLO26n mendeteksi lokasi gangguan, MobileNetV3 mengklasifikasi kondisi (mencocokkan gambar dengan dataset gambar penyakit padi), lalu Plant Health Model menetapkan status kesehatan dan rekomendasi. **Sensor IoT berperan sebagai validator:** diagnosis kamera tidak diubah, tetapi diperiksa terhadap suhu, kelembapan udara (rata-rata 24 jam dan jam basah), kelembapan tanah, dan pH, sehingga hasilnya *didukung*, *sebagian didukung*, atau *tidak didukung* sensor. Bila daun tampak menguning, sensor dipakai mencari penyebabnya (mis. suhu ≥ 35 °C, tanah kering, pH di luar 5,5–7,0, fase pemasakan, atau kemungkinan kurang nitrogen). Saran tindakan dari sensor digabung dengan saran Plant Health Model. Penyakit lain yang juga terdeteksi kamera dengan keyakinan lebih rendah (≥ 35 %, maks. 2) ditampilkan sebagai **kemungkinan penyakit lain**, masing-masing dengan hasil validasi sensornya; diagnosis utama tetap pilihan Plant Health Model. Seluruh proses berjalan **on-device** dan citra tidak dikirim ke server. Versi model dicatat pada setiap pemeriksaan. | FR-25 – FR-32, NFR-12, NFR-17 |
| **Visualisasi hasil (AR)** | **Scan 2D:** kotak deteksi, nama tanaman, panel Kesehatan, Kematangan, dan Penyakit, serta kartu ringkasan hasil. **Scan AR** (tombol **AR** di halaman Scan): kamera dipegang ARCore; setelah hasil stabil ±1,5 detik, kartu label 3D (penyakit, status, keyakinan, jarak, saran tindakan utama, dan hasil validasi sensor) ditempel pada **Anchor** di titik tanaman, sehingga tetap berada di tanaman saat HP digeser atau diputari. Titik dicari lewat Depth API, titik fitur, atau *Instant Placement*. Label yang berdekatan diringkas agar tidak bertumpuk. **Label dapat diketuk** untuk membuka detail: validasi tiap sensor, penyebab daun menguning, dan semua saran tindakan. Hasil AR ikut tersimpan ke Riwayat dengan tanda Scan AR. HP tanpa ARCore diarahkan ke Scan 2D. Keduanya disertai keterangan bahwa AR bukan alat diagnosis. | FR-33 – FR-36, NFR-13, NFR-21 |
| **AI Assistant (Ask AgroLens)** | Halaman percakapan dengan konteks hasil scan terbaru, chip pertanyaan cepat (panen, pengairan, risiko), dan tombol **Selesai**. Dapat dibuka dari hasil Scan, Home, dan tab Chat di Notifikasi. Hanya ringkasan teks hasil Scan dan data sensor yang menjadi konteks, bukan citra. Jawaban dihasilkan NLP di perangkat ([`docs/nlp.md`](docs/nlp.md)), tanpa internet. | FR-37 – FR-41 (FR-41 sebagian) |
| **Riwayat Pemeriksaan** | Strip tanggal mingguan, skor kesehatan dengan ringkasan sensor, konsistensi periksa dan total bulan ini, serta kartu pemeriksaan: hasil Computer Vision, *health assessment*, data sensor saat pemeriksaan (suhu, kelembapan udara, pH, kelembapan tanah), validasi sensor IoT terhadap hasil kamera, waktu validasi, versi model, dan rekomendasi. Disimpan lokal lalu disinkronkan ke cloud. | FR-42 – FR-46 |
| **Notifikasi** | Tab Notifikasi dan Chat. Pemberitahuan saat parameter sensor keluar atau kembali ke batas ideal, saat perangkat IoT terputus atau tersambung, dan saat kesehatan padi perlu perhatian. Juga muncul di **status bar HP** saat aplikasi di latar belakang atau ditutup (pengingat terjadwal dan push notification FCM). Lihat [Notifikasi di luar aplikasi](#notifikasi-di-luar-aplikasi). | FR-48, FR-50, FR-51, FR-53 |
| **Akun dan Pengaturan** | Data diri, kelola perangkat IoT beserta status koneksi, riwayat scan, preferensi notifikasi, bahasa, satuan, pusat bantuan, dan informasi aplikasi. | FR-47 – FR-49, FR-52 – FR-54 |
| **Bahasa Indonesia / English** | Seluruh tampilan, hasil diagnosis, saran, validasi sensor, notifikasi, dan Scan AR (termasuk HUD dan label Unity) dapat ditampilkan dalam bahasa Inggris. Lihat [Bahasa aplikasi](#bahasa-aplikasi). | Preferensi bahasa (Akun) |

---

## Teknologi yang Digunakan

**Aplikasi mobile**
- [Flutter](https://flutter.dev) (Dart SDK ≥ 3.10), Material 3. Target: Android (`minSdk` 26)
- [`camera`](https://pub.dev/packages/camera): pratinjau kamera dan *image stream* untuk analisis per frame
- [`tflite_flutter`](https://pub.dev/packages/tflite_flutter): inferensi model TFLite di perangkat
- [`firebase_core`, `firebase_auth`, `firebase_database`](https://firebase.flutter.dev) dan [`google_sign_in`](https://pub.dev/packages/google_sign_in)
- [`shared_preferences`](https://pub.dev/packages/shared_preferences): penyimpanan lokal (akun mode web, riwayat, notifikasi, chat, pengaturan)

**Kecerdasan buatan (berjalan di perangkat)**

| Model | Fungsi | Berkas | Masukan |
|---|---|---|---|
| YOLO26n v2 | Deteksi lokasi gangguan | `assets/models/yolo/agrolens_yolo26n_v2.tflite` | 416 × 416 |
| MobileNetV3 v1 (CNN) | Klasifikasi kondisi | `assets/models/cnn/agrolens_cnn_v1.tflite` | 224 × 224 |
| Plant Health Model v4 | Menggabungkan hasil YOLO, CNN, dan data sensor | `lib/ml/plant_health_model.dart` | — |

Kelas yang dikenali: **Blast, Blight (hawar daun bakteri), Brown Spot, Tungro, dan Healthy**. Konfigurasi model (label, ukuran masukan, delegate, jumlah thread) ada di `assets/models/model_info.json`. Kematangan malai dihitung dari analisis warna (HSV), bukan dari model.

**IoT (sesuai SRS 2.4 dan 4.5)**
- ESP32 DevKitC V1 dengan ESP32 DOIT V1 30P Base Plate, Arduino IDE
- DHT22 (suhu dan kelembapan udara), sensor pH tanah, Soil Moisture + Probe, OLED I2C 0,96"

| Komponen | Pin ESP32 |
|---|---|
| DHT22 (DATA) | GPIO 4 |
| Sensor kelembapan tanah (A0) | GPIO 35 |
| Sensor pH tanah DMS (sinyal analog / kontrol) | GPIO 34 / GPIO 13 |
| OLED I2C (SDA / SCL) | GPIO 21 / GPIO 22 |

**Cloud/Backend**
- Firebase Realtime Database, Firebase Authentication, dan Firebase Security Rules (`database.rules.json`)

**Augmented Reality**
- Google ARCore 1.45 (mode *AR Optional*: aplikasi tetap bisa dipasang di HP tanpa ARCore).
- Kode native Kotlin ([`android/.../ar/`](android/app/src/main/kotlin/com/kelompok404/agrolens/ar)) ditampilkan di Flutter sebagai *platform view*; gambar kamera ARCore dianalisis oleh model yang sama dengan Scan 2D.
- Tampilan Scan AR versi Unity 2022.3 (AR Foundation 5.2, ARCore, URP) di [`unity/Agrolens_AR_PTC`](unity/Agrolens_AR_PTC). Unity hanya menampilkan hasil; diagnosis tetap dibuat Flutter. Disematkan ke aplikasi dengan paket [`flutter_embed_unity`](https://pub.dev/packages/flutter_embed_unity) ([`lib/features/ar/unity_scan_page.dart`](lib/features/ar/unity_scan_page.dart)).

---

## Status Implementasi per Komponen

Setiap sumber data dipisah lewat *interface* di [`lib/data.dart`](lib/data.dart), sehingga dapat diganti tanpa mengubah antarmuka (NFR-16, NFR-17).

| Komponen | Implementasi saat ini | Catatan / rencana |
|---|---|---|
| `SensorService` | Android: `FirebaseSensorService` membaca `devices/agrolens-01` di Realtime Database (data dari ESP32). Web: `MockSensorService` (simulasi) | Perangkat dianggap terputus bila tidak ada data baru selama 60 detik |
| Computer Vision | `ScanSession` + `ScanWorker` (isolate): YOLO26n dan MobileNetV3 (TFLite) di perangkat, validasi stabil ±1,5 detik (`ScanValidator`) | Tanpa kamera atau model gagal dimuat, Scan berjalan dalam mode simulasi (`HeuristicScanService`) |
| Kematangan malai | Analisis warna HSV per frame (`HeuristicScanService`) | Bukan keluaran model |
| `PlantHealthModel` | `lib/ml/plant_health_model.dart`: menggabungkan deteksi YOLO, probabilitas CNN, dan data sensor. Status: terindikasi, sehat, waspada, tidak pasti | Data sensor lebih tua dari 15 menit tetap dipakai sebagai data terakhir yang tersimpan (FR-32), ditandai "bukan data terkini" beserta waktu pembacaannya |
| Validasi sensor | `lib/ml/sensor_validation.dart`: memeriksa diagnosis kamera dengan data sensor (faktor suhu EPIRICE, kelembapan ≥ 90 % sebagai daun basah, tanah kering/tergenang, pH) dan mencari penyebab daun menguning. Hasil dan saran tersimpan di Riwayat | Sensor tidak bisa memastikan tungro (ditularkan wereng hijau). Diagnosis tetap dari kamera |
| `ChatService` | `NlpChatService`: NLP di perangkat (Naive Bayes + pipeline Bahasa Indonesia), konteks dari hasil scan dan data sensor | Berjalan tanpa internet; teks FR-41 di SRS perlu disesuaikan |
| Autentikasi | Android: Firebase Authentication (email/kata sandi dan Google). Web: akun lokal dengan *hash* kata sandi | Login Google memerlukan SHA-1 terdaftar di Firebase |
| Data pengguna | Android: profil, riwayat, notifikasi, dan chat disinkronkan ke `users/{uid}`, dengan cache lokal untuk offline | Citra frame hanya disimpan di memori selama aplikasi berjalan, tidak dikirim ke cloud |
| Augmented Reality | Scan 2D: overlay di atas `CameraPreview`. Scan AR: tampilan Unity (`UnityScanPage` + `unity/Agrolens_AR_PTC`, label 3D digambar Unity) bila `android/unityLibrary` ikut dibuild; bila tidak, `ArScanView` (Kotlin, ARCore) + `ArScanPage` ([`lib/features/ar`](lib/features/ar)) dengan label digambar Flutter di posisi Anchor yang diproyeksikan ARCore ±30 kali/detik | Di mode AR model berjalan di CPU biasa (TFLite bawaan), karena delegate GPU macet saat GPU dipakai ARCore dan XNNPack membuat aplikasi tertutup di HP uji; jumlah thread tercepat (4, 2, atau 1) diukur lalu disimpan |

Panduan struktur data, aturan keamanan, akun ESP32, dan cara uji tanpa ESP32 ada di [`docs/firebase.md`](docs/firebase.md).

---

## Batasan Saat Ini

- **Scan AR** lebih lambat daripada Scan 2D (uji HP: ±1–2 frame/detik, karena model berbagi CPU dengan ARCore), sehingga label baru menempel setelah HP ditahan beberapa detik. Gambar yang dianalisis berukuran 640×480 (gambar CPU ARCore). Cara kerja dan panduan uji ada di [`docs/SCAN_AR.md`](docs/SCAN_AR.md).
- **Scan AR versi Unity** membutuhkan folder `android/unityLibrary` (hasil ekspor Unity, ±565 MB) yang tidak disimpan di git. Setelah clone, ekspor ulang dari Unity (menu **AgroLens → Ekspor ke Flutter (Android)**, langkahnya di [`docs/UNITY_SCAN_AR.md`](docs/UNITY_SCAN_AR.md)); tanpa folder itu tombol AR memakai Scan AR native. Build pertama lebih lama karena kode IL2CPP Unity dikompilasi.
- **AI Assistant** berjalan on-device (NLP) sehingga tidak membutuhkan internet dan tidak mengirim data apa pun; teks SRS FR-41/§2.4 E yang menyebut layanan internet perlu disesuaikan.
- **Pemulihan kata sandi** dengan kode 6 digit membutuhkan Cloud Functions yang di-deploy (paket Blaze) dan akun email pengirim (lihat [`docs/REVISI_SRS.md`](docs/REVISI_SRS.md)). Tanpa itu aplikasi memakai tautan pemulihan Firebase.
- **Validasi sensor** memakai aturan dari literatur (EPIRICE, IRRI), belum dikalibrasi dengan data lahan sendiri. Rata-rata 24 jam baru dipakai bila riwayat sensor ≥ 12 jam; bila kurang, dipakai bacaan saat ini.
- **Alat IoT** ([`firmware/agrolens_esp32`](firmware/agrolens_esp32/README.md)) sudah mengirim data ke Firebase, tetapi pembacaan pH perlu dicek ulang (nilai 14 muncul bila probe tidak tertancap di tanah lembap) dan belum diuji di lahan. Aplikasi baru membaca satu alat (`agrolens-01`).
- **Push notification sensor** baru aktif setelah Cloud Functions `sensorAlert` dan `deviceWatch` di-deploy (paket Blaze). Sebelum itu peringatan sensor di status bar hanya muncul selama aplikasi masih hidup di latar belakang; pengingat scan dan panen tetap muncul karena dijadwalkan di HP. Notifikasi yang dikirim server saat aplikasi ditutup tidak masuk daftar Notifikasi di aplikasi; aplikasi membuat ulang peringatan bila sensor masih di luar batas saat dibuka. Semua pengguna menerima peringatan dari alat yang sama (`agrolens-01`).
- **Bahasa:** jawaban Ask AgroLens tetap berbahasa Indonesia (NLP hanya dilatih bahasa Indonesia). Riwayat dan notifikasi lama yang tersimpan sebagai teks tetap dalam bahasa saat dibuat; judul Riwayat ikut diterjemahkan karena dibentuk dari label kelas.
- **iOS** di luar ruang lingkup tahap ini.

---

## Struktur Proyek

```
agrolens_v1/
├── assets/
│   ├── images/             # Logo, latar, avatar, ikon navigasi
│   ├── models/             # model_info.json, yolo/*.tflite, cnn/*.tflite
│   └── golden/             # Data uji pencocokan hasil model (golden)
├── database.rules.json     # Firebase Security Rules
├── firmware/
│   └── agrolens_esp32/     # Firmware ESP32: baca sensor, OLED, kirim ke Firebase (lihat README di dalamnya)
├── firebase.json
├── docs/                   # REVISI_SRS, SCAN_AR, UNITY_SCAN_AR, evaluasi_model, firebase, nlp, screenshot
├── functions/              # Cloud Functions: kode 6 digit pemulihan kata sandi, push notification sensor (FCM)
├── test/                   # Unit dan widget test (ML, validasi sensor, NLP, Scan, Riwayat, kata sandi, lahan)
├── tools/                  # Skrip pendukung (pelatihan NLP, uji gerbang kotak deteksi)
├── unity/
│   └── Agrolens_AR_PTC/    # Proyek Unity tampilan Scan AR (Assets/AgroLens: skrip, editor, scene)
└── lib/
    ├── main.dart           # Entry point, inisialisasi Firebase, routing awal
    ├── cloud.dart          # Firebase: sensor, data pengguna, pesan error Auth
    ├── firebase_options.dart
    ├── data.dart           # Model data, batas ideal sensor, service (sensor, scan simulasi, chat)
    ├── state.dart          # AppState: akun, riwayat, notifikasi, perangkat, persistensi lokal
    ├── ml/                 # Modul ML: deteksi, preprocessing, Plant Health Model, validator, worker isolate
    ├── features/
    │   ├── ar/             # Scan AR: halaman Unity (unity_scan_page), protokol pesan Unity,
    │   │                   # Scan AR native + kanal ke ARCore (Kotlin di android/.../ar)
    │   └── scan_live/      # Sesi scan real-time, jembatan ML-aplikasi, riwayat scan,
    │                       # halaman uji model (self-test) dan benchmark runtime
    └── screens/
        ├── landing.dart       # Landing Page
        ├── auth.dart          # Login, daftar, lupa sandi, verifikasi, sandi baru
        ├── shell.dart         # Navigasi bawah (Utama, Monitor, Deteksi, Riwayat, Akun)
        ├── home.dart          # Home / Dashboard
        ├── monitor.dart       # Monitoring sensor IoT
        ├── scan.dart          # Scan real-time + overlay hasil (tombol AR -> Scan AR)
        ├── chat.dart          # Ask AgroLens (AI Assistant)
        ├── done.dart          # Pemeriksaan selesai
        ├── history.dart       # Riwayat pemeriksaan
        ├── notifications.dart # Notifikasi dan daftar chat
        ├── account.dart       # Akun dan preferensi
        ├── pages.dart         # Data diri, perangkat IoT, notifikasi, bantuan
        └── common.dart        # Warna, widget bersama, bottom bar
```

---

## Instalasi dan Menjalankan Proyek

### Prasyarat
- Flutter SDK (channel stable, Dart ≥ 3.10). Cek dengan `flutter doctor`.
- Android Studio + Android SDK, atau perangkat Android fisik (Android 8.0 / API 26 ke atas) dengan *USB debugging* aktif.
- Git.
- Berkas `android/app/google-services.json` dari proyek Firebase (untuk login dan sinkronisasi cloud).

### Langkah

1. Clone repositori:
   ```bash
   git clone <url-repositori>
   ```
2. Masuk ke folder proyek dan unduh dependensi:
   ```bash
   cd agrolens_v1
   ```
   ```bash
   flutter pub get
   ```
3. Hubungkan perangkat Android atau jalankan emulator, lalu cek perangkat yang terdeteksi:
   ```bash
   flutter devices
   ```
4. Jalankan aplikasi:
   ```bash
   flutter run
   ```
   Untuk performa inferensi yang mendekati penggunaan nyata, jalankan dalam mode rilis:
   ```bash
   flutter run --release
   ```
5. (Untuk pemulihan kata sandi kode 6 digit dan push notification sensor) Terapkan aturan database dan deploy Cloud Functions, lihat langkah lengkapnya di [`docs/REVISI_SRS.md`](docs/REVISI_SRS.md#menjalankan-project) dan [Notifikasi di luar aplikasi](#notifikasi-di-luar-aplikasi):
   ```bash
   firebase deploy --only database,functions
   ```
6. (Opsional) Buat APK rilis:
   ```bash
   flutter build apk --release
   ```
   File APK ada di `build/app/outputs/flutter-apk/app-release.apk`.

### Catatan penggunaan
- **Akun (Android):** daftar akun baru dengan email dan kata sandi; akun tersimpan di Firebase Authentication. *Masuk dengan Google* tersedia setelah provider Google dan SHA-1 dikonfigurasi (lihat [`docs/firebase.md`](docs/firebase.md)).
- **Akun demo (web/pratinjau):** `404notfound@gmail.com` / `agrolens123`.
- **Izin:** saat pertama membuka **Scan**, aplikasi meminta izin kamera. Jika kamera atau model tidak tersedia (misalnya emulator tanpa kamera atau versi web), Scan otomatis berjalan dalam **mode simulasi**.
- **Model AI** hanya berjalan di Android. Versi web hanya untuk pratinjau antarmuka.
- **Data sensor:** untuk uji tanpa ESP32, buat node `devices/agrolens-01/latest` secara manual di Realtime Database (lihat [`docs/firebase.md`](docs/firebase.md)).
- **Bahasa:** lihat [Bahasa aplikasi](#bahasa-aplikasi).
- **Pengujian dan analisis kode:**
  ```bash
  flutter analyze
  ```
  ```bash
  flutter test
  ```

---

## Notifikasi di luar aplikasi

Notifikasi AgroLens muncul di status bar dan layar kunci HP, tidak hanya di daftar Notifikasi.

| Jenis | Kapan muncul di status bar | Cara kerja |
|---|---|---|
| Pengingat scan harian, jadwal panen (H-14, H-7, hari panen) | Pukul ±07.00, walaupun aplikasi ditutup atau HP baru dinyalakan ulang | Dijadwalkan ke Android oleh aplikasi ([`lib/system_notifications.dart`](lib/system_notifications.dart)), 7 hari ke depan. Jadwal diperbarui setiap kali aplikasi dibuka, preferensi atau bahasa diganti, data lahan berubah, atau scan dilakukan (pengingat hari itu dibatalkan). |
| Sensor di luar / kembali ke batas ideal, perangkat IoT terputus / tersambung | Saat aplikasi di latar belakang atau ditutup | Aplikasi yang masih hidup menampilkan notifikasinya sendiri. Bila aplikasi sudah ditutup, Cloud Function `sensorAlert` (dipicu tiap ESP32 menulis `devices/{id}/latest`) dan `deviceWatch` (tiap 5 menit) mengirim push notification lewat FCM ([`functions/index.js`](functions/index.js), [`functions/sensor_logic.js`](functions/sensor_logic.js)). |
| Kesehatan padi perlu perhatian, info akun | Saat aplikasi di latar belakang | Ditampilkan aplikasi. |

- **Tidak dobel:** notifikasi dari aplikasi dan dari server memakai tag yang sama (`sensor_ph`, `device`, ...), sehingga Android mengganti notifikasi lama alih-alih menambah baru. Saat aplikasi sedang dibuka, notifikasi hanya masuk daftar di aplikasi.
- **Tidak berulang:** server hanya mengirim saat status sensor berubah (normal → di luar batas → normal), dengan jeda minimal 5 menit per sensor. Status terakhir disimpan di `pushState/{deviceId}` (tidak bisa dibaca aplikasi).
- **Token HP** disimpan di `pushTokens/{uid}/{key}` beserta bahasa, preferensi *Sensor di luar batas ideal*, dan sensor yang aktif, sehingga notifikasi server mengikuti bahasa dan pengaturan pengguna. Token dihapus saat keluar akun.
- **Mengetuk notifikasi** membuka halaman terkait (Monitor, Scan, atau Perangkat IoT).
- **Izin:** Android 13+ meminta izin notifikasi setelah pengguna masuk. Bila ditolak, aktifkan lewat Pengaturan HP → Aplikasi → AgroLens → Notifikasi.
- **HP dengan penghemat baterai agresif** (Infinix/XOS, Xiaomi, Oppo, Vivo): aktifkan *Mulai otomatis* (Auto-start) untuk AgroLens dan setel baterai ke *Tidak dibatasi*, supaya pengingat terjadwal dan push notification tidak ditahan sistem.

**Mengaktifkan push notification sensor** (sekali, butuh paket Blaze; Cloud Scheduler gratis untuk 3 job):
```bash
cd functions && npm install && npm test && cd ..
```
```bash
firebase deploy --only database,functions
```
Perintah ini juga menerapkan aturan `pushTokens` dan `pushState` di [`database.rules.json`](database.rules.json). Fungsi berjalan di `asia-southeast1`, sama dengan lokasi Realtime Database. ESP32 mengirim data tiap 20 detik (±130.000 pemanggilan `sensorAlert` per bulan, masih di dalam kuota gratis).

---

## Bahasa aplikasi

Bahasa bawaan adalah **Indonesia**. Bahasa diganti di **Akun → Pengaturan → Bahasa** atau lewat tombol **ID | EN** di Landing dan Login. Pilihan langsung berlaku tanpa restart (halaman yang sedang terbuka ikut berganti) dan disimpan di perangkat (`SharedPreferences`, kunci `lang`).

- **Cara kerja:** teks ditulis berpasangan di kode, `tr('Teks Indonesia', 'English text')` ([`lib/l10n.dart`](lib/l10n.dart)). Cara ini dipilih daripada file ARB karena banyak teks dibuat di luar widget (status aplikasi, notifikasi, Plant Health Model, validasi sensor, pesan ke Unity) sehingga tidak punya `BuildContext`, dan teks Indonesia tetap terbaca langsung di kode. Widget bawaan Flutter (tombol dialog, pemilih tanggal) memakai `flutter_localizations`.
- **Diagnosis:** nama penyakit, `describeHealth`, saran Plant Health Model, validasi sensor, dan notifikasi sensor dibuat dalam bahasa yang sedang dipilih. Desimal memakai koma (Indonesia) atau titik (English).
- **Ask AgroLens:** tampilan berbahasa Inggris, tetapi jawaban tetap berbahasa Indonesia karena NLP hanya mengenal bahasa Indonesia. Konteks hasil scan selalu disusun dalam bahasa Indonesia.
- **Scan AR Unity:** Flutter mengirim `{"type":"lang","lang":"en"}` saat Unity siap dan setiap bahasa diganti; Unity menulis ulang HUD, label 3D, dan lembar detail ([`Loc.cs`](unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/Loc.cs)). Perubahan C# ini membutuhkan ekspor ulang `android/unityLibrary`.
- **Belum diterjemahkan:** halaman pengembang (demo scan, benchmark, uji model) dan data contoh mode web.

## Screenshot Tampilan Aplikasi

| Landing Page | Login | Home / Dashboard | Monitoring |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/01-landing.jpg" width="200"> | <img src="docs/screenshots/02-login.jpg" width="200"> | <img src="docs/screenshots/03-home.png" width="200"> | <img src="docs/screenshots/04-monitoring.jpg" width="200"> |

| Scan Real-time | Hasil Scan | Ask AgroLens | Riwayat |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/05-scan-realtime.jpg" width="200"> | <img src="docs/screenshots/06-scan-ar.jpg" width="200"> | <img src="docs/screenshots/07-ask-agrolens.jpg" width="200"> | <img src="docs/screenshots/08-riwayat.jpg" width="200"> |

| Akun & Pengaturan | Sensor Terputus | Notifikasi |
|:---:|:---:|:---:|
| <img src="docs/screenshots/09-akun.jpg" width="200"> | <img src="docs/screenshots/10-sensor-terputus.jpg" width="200"> | <img src="docs/screenshots/11-notifikasi.jpg" width="200"> |

> Screenshot di atas diambil dari versi sebelumnya (build web, mode simulasi) dan perlu diperbarui agar sesuai dengan tampilan terbaru.

---

## Informasi Pengembang

**Kelompok 404 not Found**
Program Studi Ilmu Komputer, Jurusan Teknik Elektro dan Komputer
Institut Teknologi Bacharuddin Jusuf Habibie (ITH), Parepare, 2026

| Nama | NIM | 
|---|---|
| Aprilianti Saputri | 241011005 |
| Hera Andira | 241011009 |
| Nurul A'inun Qalbiy. H | 241011027 |
| Aidhil Anggara | 241011038 |

Dokumen acuan: *Software Requirements Specification (SRS) AgroLens*, Kelompok 404 not Found.