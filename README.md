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
| Augmented Reality berbasis ARCore | ✅ Mode **Scan AR**: label hasil menempel pada tanaman lewat Anchor ARCore (FR-33 – FR-36). Tombol **Deteksi** langsung membuka Scan AR; HP tanpa ARCore mendapat penjelasan bahwa Scan membutuhkan ARCore |
| Tampilan Scan AR versi Unity | 🟡 Proyek Unity ([`unity/Agrolens_AR_PTC`](unity/Agrolens_AR_PTC), AR Foundation + ARCore) selesai dan berjalan dalam mode demo: HUD pindai, label 3D, lembar detail berisi faktor lingkungan PHM v5 dan penyakit lain yang juga terdeteksi ([`docs/UNITY_SCAN_AR.md`](docs/UNITY_SCAN_AR.md)). Disematkan ke aplikasi lewat `flutter_embed_unity`: tombol **Deteksi** selalu membuka tampilan Unity (Scan AR native sudah dihapus). Tampilan baru: kartu hasil (istilah PHM v5, risiko, saran utama), panduan singkat saat pertama dibuka, dan dok bawah (Bersihkan · tombol pindai untuk jeda/lanjut · Panduan) |
| AI Assistant (Ask AgroLens) | ✅ NLP on-device (Naive Bayes + pipeline Bahasa Indonesia, [`docs/nlp.md`](docs/nlp.md)); berjalan tanpa internet |
| Pemulihan kata sandi dengan kode 6 digit (FR-05 s.d. FR-08) | ✅ Cloud Functions [`firmware/functions/`](firmware/functions/) + halaman Verifikasi Kode & Kata Sandi Baru. Bila fungsi belum di-deploy, aplikasi menawarkan tautan pemulihan Firebase sebagai cadangan |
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
| **Lupa Kata Sandi** | Pengguna memasukkan email terdaftar, lalu menerima **kode verifikasi 6 digit** lewat email (Cloud Functions). Kode diperiksa server, berlaku 10 menit, sekali pakai, maksimal 5 kali salah, dapat dikirim ulang setelah 60 detik, dan paling banyak 5 kode per email dalam 24 jam. Setelah itu pengguna membuat kata sandi baru (minimal 8 karakter, kombinasi angka dan simbol). Bila fungsi server belum di-deploy, aplikasi menawarkan tautan pemulihan Firebase sebagai cadangan. Mode web memakai alur kode demo. | FR-05 – FR-08 |
| **Home / Dashboard** | Sapaan, lokasi lahan, suhu dan waktu data terakhir, kartu **Ringkasan Kondisi Tanaman** (4 sensor: suhu udara, pH tanah, kelembapan tanah, kelembapan udara, masing-masing dengan bar dan status), kartu **Status Kesehatan Padi**, dan pintasan Ask AgroLens. Navigasi bawah: Utama, Monitor, Deteksi, Riwayat, Akun. | FR-09 – FR-12 |
| **Monitoring Sensor IoT** | Indikator olahan (kesehatan tanaman, kadar air, kualitas tanah), progres menuju panen, grafik **Perubahan Kesehatan** (M/B/T), grafik **Kondisi Lingkungan** (tab Suhu, Lembap Udara, Lembap Tanah, pH), dan kartu gauge tiap sensor beserta rentang ideal. Menampilkan waktu pembacaan dan peringatan bila data tidak tersedia. | FR-13 – FR-18, NFR-09 |
| **Scan Tanaman (real-time)** | Kamera belakang langsung aktif tanpa tombol ambil foto, preview, atau upload. Frame dianalisis otomatis di perangkat. Setelah tanaman terdeteksi, muncul penanda **MENGANALISIS** dan checklist tahapan. Hasil dinyatakan valid bila stabil sekitar 1,5 detik. | FR-19 – FR-24, NFR-04, NFR-06 |
| **Computer Vision dan Plant Health Model** | YOLO26n mendeteksi lokasi gangguan, MobileNetV3 mengklasifikasi kondisi (mencocokkan gambar dengan dataset gambar penyakit padi), lalu **Plant Health Model v5** menghubungkan hasil kamera dengan data IoT dan fase tanaman. Label penyakit hanya dari kamera, dengan istilah *indikasi*, *dugaan*, *tampak sehat*, atau *belum dapat dipastikan*. Hasil YOLO dan CNN digabung: CNN yang sangat yakin dapat menguatkan kotak YOLO menjadi *indikasi*, atau menahan kotak penyakit yang lemah bila tanaman jelas tampak sehat (hasilnya *belum dapat dipastikan*). Frame yang buram karena HP bergerak cepat atau terlalu gelap tidak dianalisis. Data sensor diperiksa kualitas dan kesegarannya (terkini, terlambat, usang; nilai di luar rentang atau macet tidak dipakai), lalu tiap faktor (kelembapan udara 24 jam, suhu, kelembapan tanah, pH, fase tanaman dari varietas dan tanggal tanam) dinilai *mendukung*, *tidak mendukung*, *perlu diperhatikan*, atau *tidak dapat dinilai* terhadap penyakit itu. Hasilnya tingkat risiko (rendah, sedang, tinggi) dan saran tindakan per penyakit dan fase. Penyakit lain yang juga terdeteksi kamera ikut dicatat. Acuan aturan: PHM_v5_kontrak_data.md dan PHM_v5_matriks_relasi.md. Seluruh proses berjalan **on-device** dan citra tidak dikirim ke server. Versi model dicatat pada setiap pemeriksaan. | FR-25 – FR-32, NFR-12, NFR-17 |
| **Visualisasi hasil (AR)** | **Scan AR** (tombol **Deteksi**; Scan 2D sudah dihapus): kamera dipegang ARCore; setelah hasil stabil ±1,5 detik, kartu label 3D Unity (penyakit atau dugaan, istilah PHM v5, keyakinan, saran utama, risiko) ditempel pada **Anchor** di titik tanaman, sehingga tetap berada di tanaman saat HP digeser atau diputari. Kedalaman diambil dari kelompok titik fitur ARCore terdekat di kotak tanaman (dikumpulkan ±3 detik, lalu diperhalus setelah ditempel); titik fitur tampil sebagai titik berkilau saat analisis. Label yang berdekatan diringkas agar tidak bertumpuk. Kartu hasil di bawah layar dan label yang diketuk membuka lembar detail PHM v5: relasi tiap faktor lingkungan, tingkat risiko, penyakit lain yang juga terdeteksi, dan semua saran tindakan. Hasil AR ikut tersimpan ke Riwayat dengan tanda Scan AR. HP tanpa ARCore mendapat penjelasan bahwa Scan membutuhkan ARCore. Halaman disertai keterangan bahwa AR bukan alat diagnosis. | FR-33 – FR-36, NFR-13, NFR-21 |
| **AI Assistant (Ask AgroLens)** | Halaman percakapan dengan konteks hasil scan terbaru, chip pertanyaan cepat (panen, pengairan, risiko), dan tombol **Selesai**. Dapat dibuka dari hasil Scan, Home, dan tab Chat di Notifikasi. Hanya ringkasan teks hasil Scan dan data sensor yang menjadi konteks, bukan citra. Jawaban dihasilkan NLP di perangkat ([`docs/nlp.md`](docs/nlp.md)), tanpa internet. | FR-37 – FR-41 (FR-41 sebagian) |
| **Riwayat Pemeriksaan** | Strip tanggal mingguan, skor kesehatan dengan ringkasan sensor, konsistensi periksa dan total bulan ini, serta kartu pemeriksaan: hasil Computer Vision, *health assessment*, istilah kondisi PHM v5 (indikasi, dugaan, tampak sehat, belum dapat dipastikan), tingkat risiko, fase tanaman dan HST, data sensor saat pemeriksaan (suhu, kelembapan udara, pH, kelembapan tanah) beserta kualitas dan kesegarannya, waktu validasi, versi model, dan rekomendasi. Disimpan lokal lalu disinkronkan ke cloud. | FR-42 – FR-46 |
| **Notifikasi** | Tab Notifikasi dan Chat. Pemberitahuan saat parameter sensor keluar atau kembali ke batas ideal, saat perangkat IoT terputus atau tersambung, dan saat kesehatan padi perlu perhatian. Juga muncul di **status bar HP** saat aplikasi di latar belakang, dan pengingat terjadwal tetap muncul walau aplikasi ditutup. Lihat [Notifikasi di luar aplikasi](#notifikasi-di-luar-aplikasi). | FR-48, FR-50, FR-51, FR-53 |
| **Akun dan Pengaturan** | Data diri, kelola perangkat IoT beserta status koneksi, riwayat scan, preferensi notifikasi, bahasa, satuan, pusat bantuan, dan informasi aplikasi. Menu **Model AI** berisi **Uji Model AI** (10 sampel golden diproses model di HP lalu dicocokkan dengan hasil Colab) dan **Benchmark Model AI** (kecepatan model per konfigurasi CPU/GPU/NNAPI). | FR-47 – FR-49, FR-52 – FR-54 |
| **Bahasa Indonesia / English** | Seluruh tampilan, hasil diagnosis PHM v5 (judul, narasi, faktor lingkungan, risiko, saran, catatan, kartu Hasil Diagnosis), notifikasi, Riwayat, dan Scan AR (termasuk HUD, label, dan lembar detail Unity) dapat ditampilkan dalam bahasa Inggris. Lihat [Bahasa aplikasi](#bahasa-aplikasi). | Preferensi bahasa (Akun) |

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
| YOLO26n v3 | Deteksi lokasi gangguan | `assets/models/yolo/agrolens_yolo26n_v3.tflite` | 416 × 416 |
| MobileNetV3 v3.1 (CNN) | Klasifikasi kondisi | `assets/models/cnn/agrolens_cnn_v31.tflite` | 224 × 224 |
| Plant Health Model v5 | Menggabungkan hasil YOLO dan CNN, lalu menilai faktor lingkungan (sensor 24 jam) dan fase tanaman | `lib/ml/plant_health_model.dart` | — |

Kelas yang dikenali: **Blast (blas), Blight (hawar daun bakteri), Brown Spot (bercak cokelat), Tungro, dan Healthy (sehat)**: 4 penyakit daun padi dan padi sehat. Model mendeteksi gejala penyakit, **bukan serangga hama**; wereng hijau (penular tungro) disebut di saran dan Tanya AgroLens, tetapi perlu dipantau langsung di lahan. Konfigurasi model (label, ukuran masukan, delegate, jumlah thread) ada di `assets/models/model_info.json`. Kematangan malai dihitung dari analisis warna (HSV), bukan dari model.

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
- Kanal Kotlin kecil ([`android/.../ar/ArBridge.kt`](android/app/src/main/kotlin/com/kelompok404/agrolens/ar/ArBridge.kt)) untuk cek ARCore, izin kamera, dan kondisi HP (suhu, RAM); gambar kamera dari Unity dianalisis oleh YOLO26n, MobileNetV3, dan Plant Health Model di HP.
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
| Plant Health Model v5 | `lib/ml/plant_health_model.dart`, `lib/ml/crop_context.dart`, `lib/ml/sensor_reading.dart`: relasi faktor lingkungan per penyakit (aturan BL-, HD-, BC-, TG-), ringkasan sensor 24 jam, fase tanaman, risiko, dan saran. Istilah, risiko, fase, dan kualitas sensor tersimpan di Riwayat | Data IoT tidak pernah mengganti label kamera. Tungro ditularkan wereng hijau, jadi sensor tidak menentukan risikonya; ketinggian air tidak diukur alat |
| `ChatService` | `NlpChatService`: NLP di perangkat (Naive Bayes + pipeline Bahasa Indonesia), konteks dari hasil scan dan data sensor | Berjalan tanpa internet; teks FR-41 di SRS perlu disesuaikan |
| Autentikasi | Android: Firebase Authentication (email/kata sandi dan Google). Web: akun lokal dengan *hash* kata sandi | Login Google memerlukan SHA-1 terdaftar di Firebase |
| Data pengguna | Android: profil, riwayat, notifikasi, dan chat disinkronkan ke `users/{uid}`, dengan cache lokal untuk offline | Citra frame hanya disimpan di memori selama aplikasi berjalan, tidak dikirim ke cloud |
| Augmented Reality | Scan 2D: overlay di atas `CameraPreview`. Scan AR: tampilan Unity (`UnityScanPage` + `unity/Agrolens_AR_PTC`), label 3D diikat ke Anchor ARCore dan digambar Unity | Di mode AR model berjalan di CPU biasa (TFLite bawaan), karena delegate GPU macet saat GPU dipakai ARCore dan XNNPack membuat aplikasi tertutup di HP uji; 1 thread (tercepat untuk model v3 di Benchmark Model AI) |

Panduan struktur data, aturan keamanan, akun ESP32, dan cara uji tanpa ESP32 ada di [`docs/firebase.md`](docs/firebase.md).

---

## Batasan Saat Ini

- **Scan AR** berjalan ±1–2 frame/detik di HP uji ( ±1–2 frame/detik, karena model berbagi CPU dengan ARCore), sehingga label baru menempel setelah HP ditahan beberapa detik. Gambar yang dianalisis berukuran 416 px (sisi terpanjang, sama dengan input YOLO). Cara kerja ada di [`docs/UNITY_SCAN_AR.md`](docs/UNITY_SCAN_AR.md).
- **Scan AR versi Unity** membutuhkan folder `android/unityLibrary` (hasil ekspor Unity, ±565 MB) yang tidak disimpan di git. Setelah clone, ekspor ulang dari Unity (menu **AgroLens → Ekspor ke Flutter (Android)**, langkahnya di [`docs/UNITY_SCAN_AR.md`](docs/UNITY_SCAN_AR.md)); tanpa folder itu tombol **Deteksi** hanya menampilkan pesan bahwa tampilan Scan AR belum ikut di aplikasi. Build pertama lebih lama karena kode IL2CPP Unity dikompilasi.
- **AI Assistant** berjalan on-device (NLP) sehingga tidak membutuhkan internet dan tidak mengirim data apa pun; teks SRS FR-41/§2.4 E yang menyebut layanan internet perlu disesuaikan.
- **Pemulihan kata sandi** dengan kode 6 digit membutuhkan Cloud Functions yang di-deploy (paket Blaze) dan akun email pengirim (lihat [`docs/REVISI_SRS.md`](docs/REVISI_SRS.md)). Tanpa itu aplikasi memakai tautan pemulihan Firebase.
- **Aturan lingkungan PHM v5** berasal dari literatur dan masih berstatus rancangan (mis. ambang tanah kering 70 %, cakupan warna tanaman 15 %), belum dikalibrasi dengan data lahan sendiri. Ringkasan 24 jam baru dipakai bila riwayat sensor cukup.
- **Alat IoT** ([`firmware/agrolens_esp32`](firmware/agrolens_esp32/README.md)) sudah mengirim data ke Firebase, tetapi pembacaan pH perlu dicek ulang (nilai 14 muncul bila probe tidak tertancap di tanah lembap) dan belum diuji di lahan. Aplikasi baru membaca satu alat (`agrolens-01`).
- **Peringatan sensor dan alat IoT** di status bar hanya muncul selama aplikasi masih hidup (dibuka atau di latar belakang). Push notification dari server saat aplikasi ditutup total tidak dipakai karena Cloud Functions butuh paket Firebase Blaze (berbayar); proyek memakai paket Spark (gratis). Pengingat scan dan jadwal panen tidak terpengaruh karena dijadwalkan di HP.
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
│   ├── functions/          # Cloud Functions: kode 6 digit pemulihan kata sandi
│   └── agrolens_esp32/     # Firmware ESP32: baca sensor, OLED, kirim ke Firebase (lihat README di dalamnya)
├── firebase.json
├── docs/                   # REVISI_SRS, SCAN_AR, UNITY_SCAN_AR, evaluasi_model, firebase, nlp, screenshot
├── test/                   # Unit dan widget test (ML, PHM v5, NLP, Scan AR, Riwayat, kata sandi, lahan, notifikasi)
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
    │   │                   # kanal cek ARCore/izin kamera/kondisi HP (Kotlin di android/.../ar)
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
5. (Untuk pemulihan kata sandi kode 6 digit) Terapkan aturan database dan deploy Cloud Functions, lihat langkah lengkapnya di [`docs/REVISI_SRS.md`](docs/REVISI_SRS.md#menjalankan-project):
   ```bash
   firebase deploy --only database,functions
   ```
6. (Opsional) Buat APK rilis:
   ```bash
   flutter build apk --release
   ```
   File APK ada di `build/app/outputs/flutter-apk/app-release.apk`. Tanpa `android/key.properties`, APK ini ditandatangani kunci debug dan hanya cocok untuk uji di HP sendiri. Untuk APK yang dibagikan, lihat [`docs/rilis_android.md`](docs/rilis_android.md).

### Catatan penggunaan
- **Akun (Android):** daftar akun baru dengan email dan kata sandi; akun tersimpan di Firebase Authentication. *Masuk dengan Google* tersedia setelah provider Google dan SHA-1 dikonfigurasi (lihat [`docs/firebase.md`](docs/firebase.md)).
- **Akun demo (web/pratinjau):** `404notfound@gmail.com` / `agrolens123`.
- **Izin:** saat pertama membuka **Scan**, aplikasi meminta izin kamera. Jika kamera atau model tidak tersedia (misalnya emulator tanpa kamera atau versi web), Scan otomatis berjalan dalam **mode simulasi**.
- **Model AI** hanya berjalan di Android. Versi web hanya untuk pratinjau antarmuka.
- **Data sensor:** hanya akun yang dihubungkan ke alat di `userDevices/<UID>/agrolens-01` yang bisa membacanya. Untuk uji tanpa ESP32, buat node `devices/agrolens-01/latest` secara manual di Realtime Database (lihat [`docs/firebase.md`](docs/firebase.md)).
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

Notifikasi AgroLens muncul di status bar dan layar kunci HP, tidak hanya di daftar Notifikasi. Semuanya berjalan di HP ([`lib/system_notifications.dart`](lib/system_notifications.dart), paket `flutter_local_notifications`), tanpa server, sehingga tetap gratis di paket Firebase Spark.

| Jenis | Kapan muncul di status bar |
|---|---|
| Pengingat scan harian, jadwal panen (H-14, H-7, hari panen) | Pukul ±07.00, **walaupun aplikasi ditutup** atau HP baru dinyalakan ulang. Dijadwalkan ke Android 7 hari ke depan dan diperbarui setiap kali aplikasi dibuka, preferensi atau bahasa diganti, data lahan berubah, atau scan dilakukan (pengingat hari itu dibatalkan). |
| Sensor di luar / kembali ke batas ideal, perangkat IoT terputus / tersambung, kesehatan padi perlu perhatian | Saat aplikasi **di latar belakang** (masih hidup). Saat aplikasi ditutup total, tidak ada yang memeriksa data sensor, jadi peringatan baru muncul ketika aplikasi dibuka lagi. |

- Saat aplikasi sedang dibuka, notifikasi hanya masuk daftar di aplikasi (tidak dobel di status bar).
- Satu sensor hanya punya satu notifikasi di status bar; notifikasi baru menggantikan yang lama.
- **Mengetuk notifikasi** membuka halaman terkait (Monitor, Scan, atau Perangkat IoT).
- **Izin:** Android 13+ meminta izin notifikasi setelah pengguna masuk. Bila ditolak, aktifkan lewat Pengaturan HP → Aplikasi → AgroLens → Notifikasi.
- **HP dengan penghemat baterai agresif** (Infinix/XOS, Xiaomi, Oppo, Vivo): aktifkan *Mulai otomatis* (Auto-start) untuk AgroLens dan setel baterai ke *Tidak dibatasi*, supaya pengingat terjadwal tidak ditahan sistem.
- **Push notification dari server** (peringatan sensor saat aplikasi ditutup total) tidak dipakai karena membutuhkan Cloud Functions di paket Blaze (berbayar).

---

## Bahasa aplikasi

Bahasa bawaan adalah **Indonesia**. Bahasa diganti di **Akun → Pengaturan → Bahasa** atau lewat tombol **ID | EN** di Landing dan Login. Pilihan langsung berlaku tanpa restart (halaman yang sedang terbuka ikut berganti) dan disimpan di perangkat (`SharedPreferences`, kunci `lang`).

- **Cara kerja:** teks ditulis berpasangan di kode, `tr('Teks Indonesia', 'English text')` ([`lib/l10n.dart`](lib/l10n.dart)). Cara ini dipilih daripada file ARB karena banyak teks dibuat di luar widget (status aplikasi, notifikasi, Plant Health Model, pesan ke Unity) sehingga tidak punya `BuildContext`, dan teks Indonesia tetap terbaca langsung di kode. Widget bawaan Flutter (tombol dialog, pemilih tanggal) memakai `flutter_localizations`.
- **Diagnosis:** nama penyakit, judul kondisi, narasi kamera–sensor, relasi faktor lingkungan, risiko, saran, dan catatan PHM v5 (`lib/ml/plant_health_model.dart`), kartu Hasil Diagnosis, serta notifikasi sensor dibuat dalam bahasa yang sedang dipilih. Teks diagnosis disusun saat pindaian, jadi hasil yang sudah tersimpan di Riwayat tetap dalam bahasa saat pemeriksaan. Desimal memakai koma (Indonesia) atau titik (English).
- **Ask AgroLens:** tampilan berbahasa Inggris, tetapi jawaban tetap berbahasa Indonesia karena NLP hanya mengenal bahasa Indonesia. Konteks hasil scan selalu disusun dalam bahasa Indonesia.
- **Scan AR Unity:** Flutter mengirim `{"type":"lang","lang":"en"}` saat Unity siap dan setiap bahasa diganti; Unity menulis ulang HUD, label 3D, dan lembar detail ([`Loc.cs`](unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/Loc.cs)). Perubahan C# ini membutuhkan ekspor ulang `android/unityLibrary`.
- **Belum diterjemahkan:** data contoh mode web dan baris info teknis di Scan AR (fps, waktu inferensi).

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