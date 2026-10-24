# AgroLens

**Sistem Cerdas Pemantauan dan Diagnosis Kesehatan Tanaman Padi Berbasis IoT, Computer Vision, dan Augmented Reality**

AgroLens adalah aplikasi mobile pendamping petani padi. Aplikasi ini menggabungkan data lingkungan dari sensor IoT (suhu udara, pH tanah, kelembapan tanah) dengan analisis visual dari kamera smartphone. Hasilnya diolah oleh *Plant Health Model* menjadi penilaian kesehatan tanaman, lalu ditampilkan sebagai overlay *Augmented Reality* di layar kamera. Ada juga AI Assistant (**Ask AgroLens**) yang menjelaskan hasilnya.

Alur penggunaan dibuat sesederhana mungkin: **Scan → Pahami → Pantau → Tindak**.

> Hasil analisis AgroLens adalah informasi pendukung dan **tidak menggantikan** pemeriksaan penyuluh atau ahli pertanian. AR hanya media visualisasi hasil analisis, bukan alat diagnosis.

---

## Fitur Aplikasi

| Fitur | Keterangan | Kebutuhan SRS |
|---|---|---|
| **Landing Page** | Pengenalan AgroLens dengan ilustrasi sawah. Pengguna menggeser slider **"Mulai Sekarang"**, lalu mengetuk tombol **"Mulai Sekarang »"** (After Landing) untuk masuk. | FR-03 |
| **Registrasi & Login** | Daftar dengan nama, email, dan kata sandi. Ada verifikasi kode, lupa kata sandi, dan logout. Kata sandi disimpan dalam bentuk *hash*, bukan teks biasa. | FR-01, FR-02, NFR-11 |
| **Home / Dashboard** | Ringkasan kondisi tanaman dan lingkungan, waktu pembacaan sensor terakhir, dan status pemeriksaan terbaru. Navigasi ke **Monitor** dan **Deteksi (Scan)** tersedia lewat bottom bar. | FR-04 – FR-07 |
| **Monitoring Sensor IoT** | Nilai terkini suhu udara, pH tanah, dan kelembapan tanah (ditambah kelembapan udara dari DHT22), lengkap dengan gauge dan batas ideal. Ada grafik riwayat lingkungan, grafik perubahan kesehatan (harian/bulanan/tahunan), dan indikator olahan **kesehatan tanaman, kadar air, kualitas tanah**. | FR-08 – FR-12 |
| **Status Perangkat & Sensor** | Status terhubung atau terputus untuk setiap sensor. Muncul peringatan jika sensor tidak tersedia, dengan tombol **"Coba lagi"**. Data lama tidak ditampilkan seolah data terkini. | FR-13, FR-42 – FR-44, NFR-08, NFR-09 |
| **Scan Tanaman (real-time)** | Kamera langsung aktif saat Scan dibuka. Setiap frame dianalisis otomatis **tanpa** mengambil, mempratinjau, atau mengunggah foto. Indikator proses tampil selama analisis. Hasil divalidasi bila stabil sekitar 1,5 detik. | FR-14 – FR-19, NFR-04, NFR-06 |
| **Computer Vision & Plant Health Model** | CV menganalisis warna malai/daun untuk menghitung kematangan dan mendeteksi bercak. *Plant Health Model* lalu menggabungkannya dengan data sensor yang tersedia untuk menghasilkan skor kesehatan. Versi model dicatat di setiap pemeriksaan. | FR-20 – FR-24, NFR-17 |
| **Augmented Reality** | Overlay hasil analisis (kesehatan, kematangan, hama, label malai/daun) tampil di atas tampilan kamera, disertai keterangan bahwa AR bukan alat diagnosis. | FR-25 – FR-28, NFR-21 |
| **AI Assistant – Ask AgroLens** | Tombol **Ask AgroLens** langsung muncul begitu hasil scan tampil di kamera. Chat terbuka sebagai panel di atas kamera, sehingga overlay AR tetap terlihat. Pengguna dapat bertanya soal panen, pengairan, hama, atau kondisi lingkungan; jawaban memakai konteks hasil scan dan data sensor. Bisa juga dibuka dari Home dan tab Chat di Notifikasi. | FR-29 – FR-32 |
| **Riwayat Pemeriksaan** | Kalender mingguan dan daftar sesi pemeriksaan. Detail tiap sesi memuat hasil CV, *health assessment*, **snapshot data sensor saat pemeriksaan**, waktu validasi, dan rekomendasi. | FR-33 – FR-36 |
| **Notifikasi** | Pemberitahuan otomatis saat parameter sensor keluar dari atau kembali ke batas ideal, saat perangkat IoT terputus atau tersambung, dan saat kesehatan padi perlu perhatian. | FR-40, FR-41 |
| **Profil & Pengaturan** | Data diri, kelola perangkat IoT, preferensi notifikasi, bahasa, satuan, pusat bantuan, dan informasi aplikasi. | FR-37 – FR-39 |

---

## Teknologi yang Digunakan

**Aplikasi mobile**
- [Flutter](https://flutter.dev) (Dart SDK ≥ 3.10), Material 3
- [`camera`](https://pub.dev/packages/camera): pratinjau kamera dan *image stream* untuk analisis per frame
- [`shared_preferences`](https://pub.dev/packages/shared_preferences): penyimpanan lokal (akun, riwayat, notifikasi, chat, pengaturan)

**Rancangan sistem lengkap (sesuai SRS)**
- **IoT:** ESP32 DevKitC V1, DHT22 (suhu & kelembapan udara), sensor pH tanah, Soil Moisture + Probe, OLED I2C, Arduino IDE
- **Cloud/Backend:** Firebase Realtime Database, Firebase Authentication, Firebase Security Rules
- **Kecerdasan buatan:** CNN (klasifikasi kondisi), YOLO (deteksi lokasi penyakit), Plant Health Model, NLP/LLM untuk AI Assistant
- **AR:** Google ARCore (perangkat Android yang kompatibel)

### Status implementasi saat ini

Setiap sumber data dipisah lewat *interface* di [`lib/data.dart`](lib/data.dart), sehingga bisa diganti ke layanan asli tanpa mengubah antarmuka (NFR-16, NFR-17):

| Komponen | Implementasi saat ini | Rencana pengganti |
|---|---|---|
| `SensorService` | Android: `FirebaseSensorService` membaca `devices/agrolens-01` di Realtime Database (data dari ESP32). Web: `MockSensorService` (simulasi) | — |
| `ScanService` | `HeuristicScanService`: analisis warna HSV per frame kamera, berjalan di perangkat | Model CNN/YOLO (TFLite) |
| `PlantHealthModel` | Skor visual dikurangi penalti untuk sensor di luar batas ideal | Model terlatih |
| `ChatService` | `MockChatService`: jawaban berbasis aturan dan konteks | API LLM melalui backend |
| Autentikasi | Android: Firebase Authentication (Email/Password dan Google). Web: akun lokal dengan *hash* kata sandi | — |
| Data pengguna | Android: profil, riwayat, notifikasi, dan chat disinkronkan ke `users/{uid}` (ada cache lokal untuk offline) | — |

Panduan lengkap struktur data, aturan keamanan, akun ESP32, dan cara uji ada di [`docs/firebase.md`](docs/firebase.md).

---

## Struktur Proyek

```
lib/
├── main.dart              # Entry point, inisialisasi Firebase, routing awal
├── cloud.dart             # Firebase: sensor dari Realtime Database, data pengguna, pesan error Auth
├── firebase_options.dart  # Dibuat FlutterFire CLI
├── data.dart              # Model data, batas ideal sensor, service (sensor, CV, PHM, chat)
├── state.dart             # AppState: akun, riwayat, notifikasi, perangkat, persistensi lokal
└── screens/
    ├── landing.dart       # Landing Page
    ├── auth.dart          # Login, daftar, verifikasi, lupa/atur ulang kata sandi
    ├── shell.dart         # Navigasi bawah (Utama, Monitor, Deteksi, Riwayat, Akun)
    ├── home.dart          # Home / Dashboard
    ├── monitor.dart       # Monitoring sensor IoT
    ├── scan.dart          # Scan real-time + overlay AR
    ├── chat.dart          # Ask AgroLens (AI Assistant)
    ├── done.dart          # Pemeriksaan selesai
    ├── history.dart       # Riwayat pemeriksaan
    ├── notifications.dart # Notifikasi & daftar chat
    ├── account.dart       # Akun & preferensi
    ├── pages.dart         # Data diri, perangkat IoT, notifikasi, bantuan
    └── common.dart        # Warna, widget bersama, bottom bar
```

---

## Instalasi dan Menjalankan Proyek

### Prasyarat
- Flutter SDK (channel stable, Dart ≥ 3.10). Cek dengan `flutter doctor`.
- Android Studio + Android SDK, atau perangkat Android fisik dengan *USB debugging* aktif.
- Git.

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
5. (Opsional) Buat APK rilis:
   ```bash
   flutter build apk --release
   ```
   File APK ada di `build/app/outputs/flutter-apk/app-release.apk`.

### Catatan penggunaan
- **Akun (Android):** daftar akun baru dengan email dan kata sandi; akun tersimpan di Firebase Authentication. *Masuk dengan Google* juga tersedia setelah provider Google dan SHA-1 dikonfigurasi (lihat [`docs/firebase.md`](docs/firebase.md)).
- **Akun demo (web/pratinjau):** `404notfound@gmail.com` / `agrolens123`.
- Saat pertama membuka **Scan**, aplikasi meminta izin kamera. Jika kamera tidak tersedia (misalnya di emulator tanpa kamera atau di versi web), Scan otomatis berjalan dalam **mode simulasi**.
- Analisis per frame memakai *image stream* kamera, jadi berjalan penuh di Android/iOS. Versi web hanya untuk pratinjau antarmuka.
- Menjalankan test dan analisis kode:
  ```bash
  flutter analyze
  ```
  ```bash
  flutter test
  ```

---

## Screenshot Tampilan Aplikasi

| Landing Page | After Landing | Login | Home / Dashboard |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/01-landing.jpg" width="200"> | <img src="docs/screenshots/01b-after-landing.jpg" width="200"> | <img src="docs/screenshots/02-login.jpg" width="200"> | <img src="docs/screenshots/03-home.jpg" width="200"> |

| Monitoring | Scan Real-time | Hasil Scan + AR | Ask AgroLens (di atas kamera) |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/04-monitoring.jpg" width="200"> | <img src="docs/screenshots/05-scan-realtime.jpg" width="200"> | <img src="docs/screenshots/06-scan-ar.jpg" width="200"> | <img src="docs/screenshots/07-ask-agrolens.jpg" width="200"> |

| Riwayat | Akun & Pengaturan | Sensor Terputus | Notifikasi |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/08-riwayat.jpg" width="200"> | <img src="docs/screenshots/09-akun.jpg" width="200"> | <img src="docs/screenshots/10-sensor-terputus.jpg" width="200"> | <img src="docs/screenshots/11-notifikasi.jpg" width="200"> |

> Screenshot diambil dari build web dalam mode simulasi (tanpa kamera dan perangkat IoT fisik).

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
