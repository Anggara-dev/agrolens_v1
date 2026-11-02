# Firmware ESP32 AgroLens

Firmware perangkat IoT AgroLens: membaca **suhu & kelembapan udara (DHT22)**, **pH tanah**, dan **kelembapan tanah**, menampilkannya di **OLED**, lalu mengirimkannya ke **Firebase Realtime Database** agar tampil di halaman Monitoring aplikasi.

```
firmware/agrolens_esp32/
├── agrolens_esp32.ino   SATU-SATUNYA file program: pengaturan (Wi-Fi, akun, kalibrasi) ada di bagian atas
└── README.md            dokumen ini
```

Di Arduino IDE cukup buka **`agrolens_esp32.ino`** (File → Open), isi bagian **PENGATURAN** di atas file, lalu **Upload**.

## 1. Komponen dan rangkaian

| Komponen | Pin modul | Pin ESP32 DevKitC V1 | Catatan |
|---|---|---|---|
| DHT22 | VCC / DATA / GND | 3V3 / **GPIO 4** (kabel oranye) / GND | Pull-up 10 kΩ DATA → 3V3 bila modul belum punya |
| Sensor kelembapan tanah | VCC / A0 / GND | 3V3 / **GPIO 35** (kabel cokelat) / GND | Diberi daya 3,3 V agar keluaran aman untuk ADC |
| Sensor pH tanah (modul DMS) | sinyal analog | **GPIO 34** (kabel ungu) | Keluaran sinyal tidak boleh > 3,3 V |
| | sinyal kontrol | **GPIO 13** (kabel biru) | Diset **HIGH** oleh firmware untuk mengaktifkan modul |
| OLED SSD1306 I2C 0,96" | VCC / SDA / SCL / GND | 3V3 / **GPIO 21** / **GPIO 22** / GND | Alamat I2C 0x3C |

Rangkaian di atas sesuai alat kelompok (base plate ESP32 CH340 / DOIT V1).

- Pin sama dengan tabel di README utama proyek.
- Sensor analog memakai **ADC1** (GPIO 32–39). Pin ADC2 tidak bisa dibaca saat Wi-Fi aktif.
- Tegangan di atas 3,3 V pada pin GPIO dapat **merusak ESP32**. Ukur keluaran sinyal sensor pH dengan multimeter sebelum dihubungkan.

## 2. Menyiapkan Arduino IDE

1. **Board:** Boards Manager → pasang **esp32 by Espressif Systems**. Pilih board **ESP32 Dev Module**.
2. **Library** (Library Manager):
   - **DHT sensor library** (Adafruit) + **Adafruit Unified Sensor**
   - **Adafruit SSD1306** + **Adafruit GFX Library**
   - **Firebase Arduino Client Library for ESP8266 and ESP32** (Mobizt), versi 4.4.x
3. Jika muncul error kompilasi dari library Firebase, coba versi board **esp32 2.0.17** (Boards Manager → pilih versi).

## 3. Menyiapkan akun perangkat di Firebase

Aturan database (`database.rules.json`) hanya mengizinkan akun perangkat yang terdaftar untuk menulis data sensor.

1. Firebase Console → **Authentication → Users → Add user**. Buat akun khusus perangkat, misalnya `esp32-agrolens01@agrolens.id`, dengan kata sandi kuat. Salin **User UID**-nya.
2. **Realtime Database → Data** → tambahkan node `deviceAccounts` → child `<User UID>` bernilai `"agrolens-01"`.
3. Pastikan isi `database.rules.json` sudah di-**Publish** di tab **Rules**.

## 4. Mengisi bagian PENGATURAN

Semua pengaturan ada di **bagian atas `agrolens_esp32.ino`**, di antara tanda `PENGATURAN (WAJIB DIISI)` dan `AKHIR PENGATURAN`:

| Baris | Isian | Diisi dengan |
|---|---|---|
| 28–29 | `WIFI_SSID`, `WIFI_PASS` | Nama dan sandi Wi-Fi **2,4 GHz** (ESP32 tidak mendukung 5 GHz) |
| 33 | `API_KEY` | `android/app/google-services.json` → `"current_key": "AIzaSy..."` |
| 36–37 | `DEV_EMAIL`, `DEV_PASS` | Akun perangkat dari langkah 3 |
| 40–41 | `DB_URL`, `DEVICE_ID` | **Jangan diubah** |
| 45–50 | Kalibrasi | Sudah berisi hasil kalibrasi alat kelompok |
| 54 | `MODE_KALIBRASI` | `0` = normal, `1` = mode kalibrasi |

**Jaga kerahasiaan.** File ini ada di GitHub. Setelah diisi sandi Wi-Fi dan akun alat, **jangan di-commit**. Cara paling aman:
1. Salin folder `agrolens_esp32` ke **luar folder proyek**, misalnya `Documents\Arduino\agrolens_esp32`.
2. Isi pengaturan di salinan itu, lalu upload dari sana.
3. File di folder proyek tetap berisi nilai contoh, sehingga aman di-commit.

Kalau terlanjur mengisi di folder proyek, kembalikan sebelum commit dengan `git restore firmware/agrolens_esp32/agrolens_esp32.ino`.

## 5. Kalibrasi

Bagian PENGATURAN sudah berisi **hasil kalibrasi alat kelompok**: `PH_V7 1,65`, `PH_V4 2,05` (buffer 4,01), `SOIL_DRY 3850`, `SOIL_WET 1420`. Kalibrasi ulang hanya bila probe/sensor diganti atau hasil pH mulai menyimpang.

Ubah `#define MODE_KALIBRASI 0` menjadi **`1`**, upload, lalu buka **Serial Monitor (115200 baud)**. Dalam mode ini data tidak dikirim ke Firebase; Serial dan OLED menampilkan nilai ADC dan tegangan pH (`ADC × 3,3 / 4095`) serta nilai ADC tanah setiap detik.

**pH (dua titik):**
1. Celupkan probe ke larutan **buffer pH 7**, tunggu angka stabil (±1 menit), catat tegangannya → `PH_V7`.
2. Bilas probe dengan air suling, celupkan ke **buffer asam (pH 4,01)**, catat → `PH_V4`. Bila buffer yang dipakai pH 4,00, ubah `PH_BUF_ACID` menjadi `4.00f`.
3. Rumus yang dipakai: `pH = 7 + (V − PH_V7) × (PH_BUF_ACID − 7) / (PH_V4 − PH_V7)`, dengan `V = ADC × 3,3 / 4095`.

**Kelembapan tanah:**
1. Sensor di udara kering → catat nilai ADC → `SOIL_DRY`.
2. Sensor tercelup air (sampai batas garis) → catat → `SOIL_WET`.

Isi nilai tersebut di bagian PENGATURAN (baris 45–50), kembalikan `MODE_KALIBRASI` ke `0`, lalu upload ulang. Catat hasil kalibrasi beserta tanggalnya di tabel ini:

| Tanggal | PH_V7 | PH_V4 | SOIL_DRY | SOIL_WET | Oleh |
|---|---|---|---|---|---|
| (kalibrasi awal) | 1,65 | 2,05 | 3850 | 1420 | Tim IoT |
| | | | | | |

## 6. Data yang dikirim

| Path | Isi | Interval |
|---|---|---|
| `devices/agrolens-01/latest` | `{ temp, hum, ph, soil, ts }` | 20 detik |
| `devices/agrolens-01/history/<push>` | `{ temp, hum, ph, soil, ts }` | 60 detik |
| `devices/agrolens-01/status` | `{ online, lastSeen }` | 20 detik |

- `ts` dan `lastSeen` memakai **waktu server Firebase** (milidetik), jadi ESP32 tidak memerlukan NTP.
- Aplikasi menganggap perangkat **terputus** bila tidak ada data baru selama **60 detik**.
- Jika DHT22 gagal dibaca, data tidak dikirim (aturan database mewajibkan `temp`).
- OLED tetap menampilkan nilai sensor walaupun Wi-Fi atau Firebase terputus. Wi-Fi dicoba sambung ulang tiap 15 detik.
- **Penanda di OLED** (kanan atas, di samping "=== MONITORING ==="): titik **penuh** = terhubung ke Firebase, titik **kosong** = offline.

## 7. Uji dan pemecahan masalah

| Gejala (Serial Monitor) | Penyebab umum |
|---|---|
| Titik-titik terus saat "Menyambung Wi-Fi" | SSID/sandi salah, atau jaringan 5 GHz |
| `Token info: ... error` / `INVALID_PASSWORD` | `DEV_EMAIL` / `DEV_PASS` salah, atau akun belum dibuat |
| `TOO_MANY_ATTEMPTS_TRY_LATER` | Login gagal berkali-kali (biasanya `DEV_PASS` salah), Firebase memblokir sementara. Cabut ESP32, perbaiki `DEV_PASS` (atau hapus dan buat ulang akun alat, lalu perbarui UID di `deviceAccounts`), tunggu ±30–60 menit, lalu nyalakan lagi |
| `>> Login Firebase GAGAL: ...` | Firmware menjelaskan penyebabnya dan menunda login berikutnya (1 menit, lalu 2, 4, … sampai 30 menit) agar akun tidak diblokir |
| `Gagal kirim ...: Permission denied` | UID akun perangkat belum terdaftar di `deviceAccounts`, aturan belum di-publish, atau nilai di luar batas validasi |
| `DHT22 gagal dibaca` | Kabel DATA, pull-up 10 kΩ, atau pin salah |
| `OLED tidak terdeteksi` | Alamat bukan 0x3C (ada modul 0x3D), atau SDA/SCL tertukar |
| pH selalu 0 atau 14 | Modul pH DMS tidak aktif (cek kabel kontrol GPIO 13), kalibrasi salah, atau kabel sinyal tidak di GPIO 34 |

**Tanda berhasil:**
- Firebase Console menampilkan `latest` yang berubah tiap ±20 detik dan `history` yang bertambah tiap menit.
- Halaman **Monitoring** di aplikasi menampilkan nilai asli dengan label **live**, dan grafik terisi.
- Mencabut daya ESP32 → dalam ±60 detik aplikasi menampilkan "Perangkat IoT tidak terhubung".
