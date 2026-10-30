// Contoh konfigurasi AgroLens ESP32.
// Salin file ini menjadi "config.h" (di folder yang sama), lalu isi nilainya.
// config.h TIDAK di-commit ke GitHub karena berisi kata sandi Wi-Fi dan akun perangkat.
#pragma once

// ---- Wi-Fi (ESP32 hanya mendukung jaringan 2,4 GHz) ----
#define WIFI_SSID "nama-wifi"
#define WIFI_PASS "sandi-wifi"

// ---- Firebase (proyek agrolens-a2723) ----
// API key: android/app/google-services.json -> client[0].api_key[0].current_key
#define API_KEY "AIza...isi-dari-google-services.json"
#define DB_URL  "https://agrolens-a2723-default-rtdb.asia-southeast1.firebasedatabase.app"

// Akun khusus perangkat (Firebase Console -> Authentication -> Users -> Add user).
// UID akun ini harus didaftarkan di Realtime Database: deviceAccounts/<UID> = "agrolens-01".
#define DEV_EMAIL "esp32-agrolens01@agrolens.id"
#define DEV_PASS  "sandi-akun-esp32"

// ID perangkat; harus sama dengan deviceId di lib/cloud.dart.
#define DEVICE_ID "agrolens-01"

// ---- Kalibrasi (isi dari hasil mode kalibrasi, lihat README.md) ----
// pH: tegangan (volt) yang terbaca di pin saat probe dicelup larutan buffer pH 7 dan pH 4.
#define PH_V7 2.50f
#define PH_V4 3.05f
// Kelembapan tanah: nilai ADC (0-4095) saat sensor di udara kering dan saat tercelup air.
#define SOIL_DRY 3200
#define SOIL_WET 1300
