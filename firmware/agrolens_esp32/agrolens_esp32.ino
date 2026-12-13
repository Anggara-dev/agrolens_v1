// AgroLens ESP32 — baca sensor -> tampil di OLED -> kirim ke Firebase Realtime Database.
//
// Data yang dikirim (dibaca aplikasi di lib/cloud.dart, divalidasi database.rules.json):
//   devices/<DEVICE_ID>/latest          {temp, hum, ph, soil, ts}   tiap 20 detik
//   devices/<DEVICE_ID>/history/<push>  {temp, hum, ph, soil, ts}   tiap 60 detik
//   devices/<DEVICE_ID>/status          {online, lastSeen}          tiap 20 detik
// Aplikasi menganggap perangkat terputus bila tidak ada data baru selama 60 detik.
//
// Board : ESP32 Dev Module (ESP32 DOIT DevKit V1 / CH340 + base plate)
// Library: DHT sensor library + Adafruit Unified Sensor, Adafruit SSD1306 + Adafruit GFX,
//          Firebase Arduino Client Library for ESP8266 and ESP32 (Mobizt, v4.4.x)
//
// Buka file ini di Arduino IDE lalu Upload. Rangkaian, kalibrasi, dan akun perangkat: lihat README.md.
//
// PENTING: file ini ada di GitHub, jadi sandi Wi-Fi & sandi akun alat TIDAK ditulis di sini.
// Tulis di file secrets.h di folder yang sama (sudah diabaikan git lewat .gitignore), isinya:
//   #define WIFI_SSID "nama wifi asli"
//   #define WIFI_PASS "sandi wifi asli"
//   #define DEV_PASS  "sandi akun alat"
// Nilai di secrets.h otomatis menggantikan placeholder di bagian PENGATURAN di bawah.

// ===================================================================================
// ============================ PENGATURAN (WAJIB DIISI) =============================
// ===================================================================================

// Nilai asli rahasia diambil dari secrets.h (tidak di-commit) bila file itu ada.
#if __has_include("secrets.h")
#include "secrets.h"
#endif

// ---- 1. WI-FI  <-- isi nilai asli di secrets.h, bukan di sini ----
//      Hanya jaringan 2,4 GHz (ESP32 tidak bisa 5 GHz). Hotspot HP boleh (pilih pita 2,4 GHz).
//      Huruf besar/kecil harus persis sama.
#ifndef WIFI_SSID
#define WIFI_SSID "nama-wifi"
#endif
#ifndef WIFI_PASS
#define WIFI_PASS "sandi-wifi"
#endif

// ---- 2. FIREBASE (proyek agrolens-a2723) ----
// API key: android/app/google-services.json -> "current_key": "AIzaSy..."
#define API_KEY "AIzaSyDx6gHDHM_nQPdlAEI46HXti5A-HYYdKNA"  // dari android/app/google-services.json (sudah terisi)
// Akun khusus alat (Firebase Console -> Authentication -> Users -> Add user).
// UID akun ini harus didaftarkan di Realtime Database: deviceAccounts/<UID> = "agrolens-01".
#ifndef DEV_EMAIL
#define DEV_EMAIL "esp32-agrolens02@agrolens.id"
#endif
#ifndef DEV_PASS
#define DEV_PASS  "sandi-akun-esp32"  // <-- isi sandi asli di secrets.h
#endif

// ---- 3. JANGAN DIUBAH ----
#define DB_URL    "https://agrolens-a2723-default-rtdb.asia-southeast1.firebasedatabase.app"
#define DEVICE_ID "agrolens-01"  // harus sama dengan deviceId di lib/cloud.dart

// ---- 4. KALIBRASI (hasil kalibrasi alat kelompok; ulangi bila probe/sensor diganti) ----
// pH (modul DMS): tegangan = ADC x 3,3 / 4095 saat probe dicelup buffer pH 7,00 dan buffer asam.
#define PH_A -0.007265f   // = -0,0333 / 4 (rumus pabrik, ADC 12-bit)
#define PH_B 8.9347f
#define PH_BUF_ACID 4.01f  // nilai pH buffer asam yang dipakai (4,01 atau 4,00)
// Kelembapan tanah: nilai ADC (0-4095) di udara kering (0 %) dan terendam air (100 %).
#define SOIL_DRY 4095
#define SOIL_WET 1229

// ---- 5. MODE ----
// 1 = mode kalibrasi: hanya menampilkan tegangan pH & ADC tanah di Serial/OLED, tidak mengirim data.
#define MODE_KALIBRASI 0

// ===================================================================================
// ===================== AKHIR PENGATURAN: kode di bawah tidak perlu diubah ==========
// ===================================================================================

#include <WiFi.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <DHT.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"

// ---- Pin (sesuai rangkaian alat: base plate ESP32 CH340 / DOIT V1) ----
#define DHT_PIN      4     // Kabel oranye: DATA DHT22
#define SOIL_PIN     35    // Kabel cokelat: A0 sensor kelembapan tanah (ADC1, input saja)
#define PH_PIN       34    // Kabel ungu: sinyal analog modul pH DMS (ADC1, input saja)
#define PH_CTRL_PIN  13    // Kontrol modul pH DMS: LOW = AKTIF, HIGH = MATI (sesuai kode penjual)
#define OLED_SDA     21
#define OLED_SCL     22
#define OLED_ADDR    0x3C  // OLED SSD1306 128x64 I2C

#define DMS_ON   LOW
#define DMS_OFF  HIGH
const unsigned long DMS_ACTIVE_MS = 10000;  // DMS aktif sebelum dibaca (kode penjual: 10 detik)
const unsigned long DMS_REST_MS   = 3000;   // DMS istirahat (kode penjual: 3 detik)

const unsigned long LATEST_MS     = 20000;  // data terkini (aplikasi: offline bila > 60 detik)
const unsigned long HISTORY_MS    = 60000;  // riwayat untuk grafik Monitoring
const unsigned long RETRY_MS      = 5000;   // baca ulang bila belum terkirim (DHT22 butuh >= 2 detik)
const unsigned long WIFI_RETRY_MS = 15000;  // jeda mencoba menyambung ulang Wi-Fi

const String DEV_PATH = String("devices/") + DEVICE_ID;

DHT dht(DHT_PIN, DHT22);
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;

FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;

unsigned long nextReadMs = 0, lastHistory = 0, lastWifiTry = 0;

// Jeda login Firebase setelah gagal: 1 menit, lalu berlipat sampai 30 menit.
// Tanpa jeda, login salah dicoba terus-menerus dan Firebase memblokir akun (TOO_MANY_ATTEMPTS_TRY_LATER).
const unsigned long AUTH_BACKOFF_MIN = 60000UL;
const unsigned long AUTH_BACKOFF_MAX = 30UL * 60000UL;
unsigned long authRetryAt = 0, authBackoff = AUTH_BACKOFF_MIN;
bool authWaiting = false;
bool historySent = false;

// Status siklus DMS (pH dibaca di latar belakang, tidak menghentikan loop)
bool dmsActive = false;
unsigned long dmsPhaseStart = 0;
bool phReady = false;   // false sampai pembacaan pH pertama selesai (~10 detik setelah menyala)
int phAdc = 0;
float phValue = NAN;

// ------------------------------------------------------------------ pembacaan sensor
// Rata-rata 20 pembacaan ADC untuk mengurangi noise sensor analog.
int avgRaw(int pin) {
  long sum = 0;
  for (int i = 0; i < 20; i++) {
    sum += analogRead(pin);
    delay(5);
  }
  return sum / 20;
}

// Rumus pH dari ADC 12-bit (lihat PENGATURAN no. 4).
float phFromAdc(int adc) {
  float ph = PH_A * adc + PH_B;
  return constrain(ph, 0.0f, 14.0f);  // aturan database menolak nilai di luar 0..14
}

// Siklus DMS penjual tanpa delay: aktif 10 detik -> baca -> istirahat 3 detik -> ulang.
// Dipanggil setiap loop.
void updatePh() {
  unsigned long now = millis();
  if (!dmsActive && now - dmsPhaseStart >= DMS_REST_MS) {
    digitalWrite(PH_CTRL_PIN, DMS_ON);       // aktifkan DMS (LOW)
    dmsActive = true;
    dmsPhaseStart = now;
  } else if (dmsActive && now - dmsPhaseStart >= DMS_ACTIVE_MS) {
    phAdc = avgRaw(PH_PIN);                   // baca setelah 10 detik aktif
    phValue = phFromAdc(phAdc);
    phReady = true;
    digitalWrite(PH_CTRL_PIN, DMS_OFF);      // matikan DMS (HIGH)
    dmsActive = false;
    dmsPhaseStart = millis();
  }
}

float soilFromRaw(int raw) {
  long pct = map(raw, SOIL_DRY, SOIL_WET, 0, 100);
  return constrain(pct, 0, 100);
}

float r1(float x) { return roundf(x * 10.0f) / 10.0f; }  // satu angka di belakang koma

// ------------------------------------------------------------------ OLED
void splash() {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextColor(SSD1306_WHITE);
  oled.setTextSize(1);
  oled.setCursor(12, 15);
  oled.println(F("SISTEM MONITORING"));
  oled.setCursor(20, 30);
  oled.println(F("TANAH & UDARA"));
  oled.setCursor(22, 45);
  oled.println(F("AgroLens IoT"));
  oled.display();
}

// Tampilan utama. Titik kanan atas: penuh = terhubung Firebase, kosong = offline.
void showReadings(float t, float h, float ph, float soil, bool online) {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(4, 0);
  oled.print(F("=== MONITORING ==="));
  if (online) oled.fillCircle(123, 3, 3, SSD1306_WHITE);
  else oled.drawCircle(123, 3, 3, SSD1306_WHITE);

  oled.setCursor(0, 16);
  oled.print(F("Suhu Udara : "));
  if (isnan(t)) oled.print(F("-- C"));
  else { oled.print(t, 1); oled.print(F(" C")); }

  oled.setCursor(0, 28);
  oled.print(F("Hum Udara  : "));
  if (isnan(h)) oled.print(F("-- %"));
  else { oled.print(h, 1); oled.print(F(" %")); }

  oled.setCursor(0, 40);
  oled.print(F("Hum Tanah  : "));
  oled.print(soil, 0);
  oled.print(F(" %"));

  oled.setCursor(0, 52);
  oled.print(F("pH Tanah   : "));
  oled.print(ph, 1);
  oled.display();
}

void showMessage(const char* l1, const char* l2) {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0);
  oled.println(F("AgroLens"));
  oled.println();
  oled.println(l1);
  oled.println(l2);
  oled.display();
}

// ------------------------------------------------------------------ login Firebase
// Penjelasan penyebab gagal login dalam Bahasa Indonesia.
const char* authHint(const String& m) {
  if (m.indexOf("INVALID_PASSWORD") >= 0 || m.indexOf("INVALID_LOGIN_CREDENTIALS") >= 0)
    return "DEV_PASS tidak sama dengan password akun alat di Firebase Authentication.";
  if (m.indexOf("EMAIL_NOT_FOUND") >= 0)
    return "Akun DEV_EMAIL belum dibuat di Firebase Authentication -> Users.";
  if (m.indexOf("USER_DISABLED") >= 0)
    return "Akun alat dinonaktifkan di Firebase Authentication.";
  if (m.indexOf("TOO_MANY_ATTEMPTS") >= 0)
    return "Firebase memblokir sementara karena terlalu banyak login gagal. Perbaiki DEV_PASS, lalu tunggu.";
  if (m.indexOf("API_KEY") >= 0 || m.indexOf("API key") >= 0)
    return "API_KEY salah salin.";
  if (m.indexOf("OPERATION_NOT_ALLOWED") >= 0)
    return "Metode masuk Email/Password belum diaktifkan di Firebase Authentication.";
  return "Periksa DEV_EMAIL, DEV_PASS, API_KEY, dan koneksi internet.";
}

void onTokenStatus(TokenInfo info) {
  tokenStatusCallback(info);  // tetap mencetak status token seperti biasa
  if (info.status == token_status_error) {
    String msg = info.error.message.c_str();
    authRetryAt = millis() + authBackoff;
    authWaiting = true;
    Serial.printf(">> Login Firebase GAGAL: %s\n", authHint(msg));
    Serial.printf(">> Login dicoba lagi dalam %lu detik.\n", authBackoff / 1000);
    authBackoff = min(authBackoff * 2, AUTH_BACKOFF_MAX);
  } else if (info.status == token_status_ready) {
    authBackoff = AUTH_BACKOFF_MIN;
    authWaiting = false;
    Serial.println(F(">> Login Firebase BERHASIL."));
  }
}

// Firebase.ready() memicu permintaan login bila belum masuk, jadi hanya dipanggil di luar masa jeda.
bool firebaseOnline() {
  if (WiFi.status() != WL_CONNECTED) return false;
  if (authWaiting && (long)(millis() - authRetryAt) < 0) return false;
  return Firebase.ready();
}

// ------------------------------------------------------------------ jaringan
void ensureWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  unsigned long now = millis();
  if (lastWifiTry != 0 && now - lastWifiTry < WIFI_RETRY_MS) return;
  lastWifiTry = now;
  Serial.println(F("Wi-Fi terputus, mencoba menyambung..."));
  WiFi.disconnect();
  WiFi.begin(WIFI_SSID, WIFI_PASS);
}

bool sendJson(const String& path, FirebaseJson& json, bool push) {
  bool ok = push ? Firebase.RTDB.pushJSON(&fbdo, path, &json) : Firebase.RTDB.setJSON(&fbdo, path, &json);
  if (!ok) {
    // "Permission denied": UID akun ESP32 belum didaftarkan di deviceAccounts, atau data ditolak validasi.
    Serial.printf("Gagal kirim %s: %s\n", path.c_str(), fbdo.errorReason().c_str());
  }
  return ok;
}

// ------------------------------------------------------------------ setup & loop
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println(F("\nAgroLens ESP32"));

  // Modul pH DMS: mulai dalam keadaan MATI; siklus aktif/istirahat diatur updatePh().
  pinMode(PH_CTRL_PIN, OUTPUT);
  digitalWrite(PH_CTRL_PIN, DMS_OFF);

  analogReadResolution(12);  // ADC 0..4095
  dht.begin();

  Wire.begin(OLED_SDA, OLED_SCL);
  oledOk = oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR);
  // Bila OLED tidak terdeteksi, alat TETAP jalan dan mengirim data (tidak berhenti).
  if (!oledOk) Serial.println(F("OLED tidak terdeteksi (cek alamat 0x3C dan kabel SDA/SCL)"));
  splash();
  delay(2500);

#if MODE_KALIBRASI
  showMessage("MODE KALIBRASI", "lihat Serial Monitor");
  Serial.println(F("MODE KALIBRASI: data tidak dikirim ke Firebase."));
#else
  // ---- Wi-Fi: nama & sandi dari bagian PENGATURAN no. 1 (WIFI_SSID, WIFI_PASS) ----
  showMessage("Menyambung Wi-Fi...", WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 20000) {
    delay(500);
    Serial.print(".");
  }
  Serial.println();
  if (WiFi.status() == WL_CONNECTED) Serial.printf("Wi-Fi tersambung, IP %s\n", WiFi.localIP().toString().c_str());
  else Serial.println(F("Wi-Fi belum tersambung; sensor tetap tampil di OLED, akan dicoba lagi."));

  // ---- Firebase: API key, URL database, dan akun alat dari bagian PENGATURAN no. 2-3 ----
  config.api_key = API_KEY;
  config.database_url = DB_URL;
  auth.user.email = DEV_EMAIL;
  auth.user.password = DEV_PASS;
  config.token_status_callback = onTokenStatus;  // status login + jeda bila gagal

  Firebase.reconnectNetwork(true);
  fbdo.setBSSLBufferSize(4096, 1024);
  fbdo.setResponseSize(2048);
  Firebase.begin(&config, &auth);
#endif
  dmsPhaseStart = millis() - DMS_REST_MS;  // siklus pH pertama langsung dimulai
}

void loop() {
#if MODE_KALIBRASI
  digitalWrite(PH_CTRL_PIN, DMS_ON);
  delay(DMS_ACTIVE_MS);
  int phRaw = avgRaw(PH_PIN);
  digitalWrite(PH_CTRL_PIN, DMS_OFF);
  int soilRaw = avgRaw(SOIL_PIN);
  Serial.printf("pH: ADC %d = %.3f V (pH hitung %.2f) | tanah: ADC %d (%.0f %%)\n", phRaw, phRaw * 3.3f / 4095.0f,
                phFromAdc(phRaw), soilRaw, soilFromRaw(soilRaw));
  if (oledOk) {
    oled.clearDisplay();
    oled.setCursor(0, 0);
    oled.println(F("MODE KALIBRASI"));
    oled.printf("\npH   : ADC %d\n", phRaw);
    oled.printf("Tanah: ADC %d\n", soilRaw);
    oled.display();
  }
  delay(DMS_REST_MS);
#else
  ensureWifi();
  updatePh();

  unsigned long now = millis();
  if ((long)(now - nextReadMs) < 0) return;  // aman saat millis() kembali ke nol (±49 hari)
  nextReadMs = now + RETRY_MS;               // default: coba lagi 5 detik bila belum terkirim

  float t = dht.readTemperature();
  float h = dht.readHumidity();
  float ph = phValue;
  float soil = soilFromRaw(avgRaw(SOIL_PIN));
  bool online = firebaseOnline();
  showReadings(t, h, ph, soil, online);  // OLED tetap jalan tanpa internet
  Serial.printf("Suhu %.1f C | Hum udara %.1f %% | Hum tanah %.0f %% | pH %.1f | %s\n", t, h, soil, ph,
                online ? "online" : "offline");

  if (isnan(t) || isnan(h)) {
    Serial.println(F("DHT22 gagal dibaca: data tidak dikirim (cek kabel DATA di GPIO 4)."));
    return;
  }
  
  if (!phReady) {
    Serial.println(F("Menunggu pembacaan pH pertama (~10 detik)..."));
    return;
  }
  
  if (!online) return;

  FirebaseJson data;
  data.set("temp", r1(t));
  data.set("hum", r1(h));
  data.set("ph", r1(ph));
  data.set("soil", r1(soil));
  data.set("ts/.sv", "timestamp");  // waktu server Firebase (milidetik)
  if (!sendJson(DEV_PATH + "/latest", data, false)) return;
  nextReadMs = now + LATEST_MS;  // terkirim: pembacaan berikutnya 20 detik lagi

  if (!historySent || now - lastHistory >= HISTORY_MS) {
    lastHistory = now;
    historySent = sendJson(DEV_PATH + "/history", data, true) || historySent;
  }

  FirebaseJson st;
  st.set("online", true);
  st.set("lastSeen/.sv", "timestamp");
  sendJson(DEV_PATH + "/status", st, false);
#endif
}