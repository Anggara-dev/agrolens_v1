# Firmware ESP32 AgroLens

Firmware perangkat IoT AgroLens: membaca **suhu & kelembapan udara (DHT22)**, **pH tanah**, dan **kelembapan tanah**, menampilkannya di **OLED**, lalu mengirimkannya ke **Firebase Realtime Database** agar tampil di halaman Monitoring aplikasi.

```
firmware/agrolens_esp32/
├── agrolens_esp32.ino   program utama
├── config.example.h     contoh konfigurasi (di-commit)
├── config.h             salinan berisi Wi-Fi, API key, akun ESP32 (TIDAK di-commit)
└── README.md            dokumen ini
```

## 1. Komponen dan rangkaian

| Komponen | Pin modul | Pin ESP32 DevKitC V1 | Catatan |
|---|---|---|---|
| DHT22 | VCC / DATA / GND | 3V3 / **GPIO 4** / GND | Pull-up 10 kΩ DATA → 3V3 bila modul belum punya |
| Soil Moisture + Probe | VCC / AOUT / GND | 3V3 / **GPIO 34** / GND | Diberi daya 3,3 V agar keluaran aman untuk ADC |
| Sensor pH tanah (mis. PH-4502C) | V+ / Po / GND | 5V / **GPIO 35** / GND | Po bisa > 3,3 V: **wajib pembagi tegangan** (mis. 10 kΩ + 20 kΩ) |
| OLED SSD1306 I2C 0,96" | VCC / SDA / SCL / GND | 3V3 / **GPIO 21** / **GPIO 22** / GND | Alamat I2C 0x3C |

- Pin sama dengan tabel di README utama proyek.
- Sensor analog memakai **ADC1** (GPIO 32–39). Pin ADC2 tidak bisa dibaca saat Wi-Fi aktif.
- Tegangan di atas 3,3 V pada pin GPIO dapat **merusak ESP32**. Ukur keluaran Po sensor pH dengan multimeter sebelum dihubungkan.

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

## 4. Konfigurasi

1. Salin `config.example.h` menjadi **`config.h`** di folder yang sama.
2. Isi:
   - `WIFI_SSID`, `WIFI_PASS`: jaringan **2,4 GHz** (ESP32 tidak mendukung 5 GHz).
   - `API_KEY`: dari `android/app/google-services.json` → `client[0].api_key[0].current_key`.
   - `DEV_EMAIL`, `DEV_PASS`: akun perangkat dari langkah 3.
   - Nilai kalibrasi dari langkah 5.

`config.h` sudah masuk `.gitignore`, jadi tidak akan ikut ter-commit.

## 5. Kalibrasi

Ubah `#define MODE_KALIBRASI 0` menjadi **`1`**, upload, lalu buka **Serial Monitor (115200 baud)**. Dalam mode ini data tidak dikirim ke Firebase; Serial dan OLED menampilkan tegangan pH dan nilai ADC soil setiap detik.

**pH (dua titik):**
1. Celupkan probe ke larutan **buffer pH 7**, tunggu angka stabil (±1 menit), catat tegangannya → `PH_V7`.
2. Bilas probe dengan air suling, celupkan ke **buffer pH 4**, catat → `PH_V4`.
3. Rumus yang dipakai: `pH = 7 + (V − PH_V7) × 3 / (PH_V7 − PH_V4)`.

**Kelembapan tanah:**
1. Sensor di udara kering → catat nilai ADC → `SOIL_DRY`.
2. Sensor tercelup air (sampai batas garis) → catat → `SOIL_WET`.

Isi keempat nilai di `config.h`, kembalikan `MODE_KALIBRASI` ke `0`, lalu upload ulang. Catat hasil kalibrasi beserta tanggalnya di tabel ini:

| Tanggal | PH_V7 | PH_V4 | SOIL_DRY | SOIL_WET | Oleh |
|---|---|---|---|---|---|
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

## 7. Uji dan pemecahan masalah

| Gejala (Serial Monitor) | Penyebab umum |
|---|---|
| Titik-titik terus saat "Menyambung Wi-Fi" | SSID/sandi salah, atau jaringan 5 GHz |
| `Token info: ... error` / `INVALID_PASSWORD` | `DEV_EMAIL` / `DEV_PASS` salah, atau akun belum dibuat |
| `Gagal kirim ...: Permission denied` | UID akun perangkat belum terdaftar di `deviceAccounts`, aturan belum di-publish, atau nilai di luar batas validasi |
| `DHT22 gagal dibaca` | Kabel DATA, pull-up 10 kΩ, atau pin salah |
| `OLED tidak terdeteksi` | Alamat bukan 0x3C (ada modul 0x3D), atau SDA/SCL tertukar |
| pH selalu 0 atau 14 | Belum dikalibrasi, atau pembagi tegangan/pin salah |

**Tanda berhasil:**
- Firebase Console menampilkan `latest` yang berubah tiap ±20 detik dan `history` yang bertambah tiap menit.
- Halaman **Monitoring** di aplikasi menampilkan nilai asli dengan label **live**, dan grafik terisi.
- Mencabut daya ESP32 → dalam ±60 detik aplikasi menampilkan "Perangkat IoT tidak terhubung".
