// AgroLens ESP32 — baca sensor -> tampil di OLED -> kirim ke Firebase Realtime Database.
//
// Data yang dikirim (dibaca aplikasi di lib/cloud.dart, divalidasi database.rules.json):
//   devices/<DEVICE_ID>/latest          {temp, hum, ph, soil, ts}   tiap 20 detik
//   devices/<DEVICE_ID>/history/<push>  {temp, hum, ph, soil, ts}   tiap 60 detik
//   devices/<DEVICE_ID>/status          {online, lastSeen}          tiap 20 detik
// Aplikasi menganggap perangkat terputus bila tidak ada data baru selama 60 detik.
//
// Board : ESP32 Dev Module (ESP32 DevKitC V1)
// Library: DHT sensor library + Adafruit Unified Sensor, Adafruit SSD1306 + Adafruit GFX,
//          Firebase Arduino Client Library for ESP8266 and ESP32 (Mobizt, v4.4.x)
// Rangkaian, kalibrasi, dan akun perangkat: lihat README.md di folder ini.

#include <WiFi.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <DHT.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"
#include "config.h"

// ---- Pin (sama dengan tabel di README utama) ----
#define DHT_PIN   4    // DHT22 DATA
#define SOIL_PIN  34   // Soil moisture AOUT (ADC1, input saja)
#define PH_PIN    35   // Sensor pH Po/AOUT (ADC1, input saja; pakai pembagi tegangan bila > 3,3 V)
#define OLED_ADDR 0x3C // OLED SSD1306 I2C (SDA 21, SCL 22)

// 1 = mode kalibrasi: hanya menampilkan tegangan pH & ADC soil di Serial/OLED, tidak mengirim data.
#define MODE_KALIBRASI 0

const unsigned long LATEST_MS  = 20000;  // data terkini (aplikasi: offline bila > 60 detik)
const unsigned long HISTORY_MS = 60000;  // riwayat untuk grafik Monitoring
const unsigned long RETRY_MS = 5000;    // jeda baca ulang bila belum online / DHT gagal (DHT22 butuh >= 2 detik)
const unsigned long WIFI_RETRY_MS = 15000;

const String DEV_PATH = String("devices/") + DEVICE_ID;

DHT dht(DHT_PIN, DHT22);
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;

FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;

unsigned long nextReadMs = 0, lastHistory = 0, lastWifiTry = 0;
bool historySent = false;

// ------------------------------------------------------------------ pembacaan sensor
float avgVolt(int pin) {
  uint32_t sum = 0;
  for (int i = 0; i < 20; i++) {
    sum += analogReadMilliVolts(pin);
    delay(5);
  }
  return sum / 20.0f / 1000.0f;
}

int avgRaw(int pin) {
  long sum = 0;
  for (int i = 0; i < 20; i++) {
    sum += analogRead(pin);
    delay(5);
  }
  return sum / 20;
}

// Kalibrasi dua titik: garis lurus melalui (PH_V7, 7) dan (PH_V4, 4).
float phFromVolt(float v) {
  float ph = 7.0f + (v - PH_V7) * (7.0f - 4.0f) / (PH_V7 - PH_V4);
  return constrain(ph, 0.0f, 14.0f);  // aturan database menolak nilai di luar 0..14
}

float soilFromRaw(int raw) {
  long pct = map(raw, SOIL_DRY, SOIL_WET, 0, 100);
  return constrain(pct, 0, 100);
}

float r1(float x) { return roundf(x * 10.0f) / 10.0f; }  // satu angka di belakang koma

// ------------------------------------------------------------------ OLED
void showReadings(float t, float h, float ph, float soil, const char* st) {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0);
  oled.printf("AgroLens   %s\n", st);
  oled.drawLine(0, 10, 127, 10, SSD1306_WHITE);
  oled.setCursor(0, 14);
  if (isnan(t)) oled.println("Suhu   : --");
  else oled.printf("Suhu   : %.1f C\n", t);
  if (isnan(h)) oled.println("Udara  : --");
  else oled.printf("Udara  : %.0f %%\n", h);
  oled.printf("pH     : %.1f\n", ph);
  oled.printf("Tanah  : %.0f %%\n", soil);
  oled.display();
}

void showMessage(const char* l1, const char* l2) {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0);
  oled.println("AgroLens");
  oled.println();
  oled.println(l1);
  oled.println(l2);
  oled.display();
}

// ------------------------------------------------------------------ jaringan
void ensureWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  unsigned long now = millis();
  if (now - lastWifiTry < WIFI_RETRY_MS && lastWifiTry != 0) return;
  lastWifiTry = now;
  Serial.println("Wi-Fi terputus, mencoba menyambung...");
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
  Serial.println("\nAgroLens ESP32");

  analogReadResolution(12);
  analogSetPinAttenuation(SOIL_PIN, ADC_11db);  // rentang ukur ±0-3,1 V
  analogSetPinAttenuation(PH_PIN, ADC_11db);
  dht.begin();

  Wire.begin(21, 22);
  oledOk = oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR);
  if (!oledOk) Serial.println("OLED tidak terdeteksi (cek alamat 0x3C dan kabel SDA/SCL)");

#if MODE_KALIBRASI
  showMessage("MODE KALIBRASI", "lihat Serial Monitor");
  Serial.println("MODE KALIBRASI: data tidak dikirim ke Firebase.");
#else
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
  else Serial.println("Wi-Fi belum tersambung; sensor tetap tampil di OLED, akan dicoba lagi.");

  config.api_key = API_KEY;
  config.database_url = DB_URL;
  auth.user.email = DEV_EMAIL;
  auth.user.password = DEV_PASS;
  config.token_status_callback = tokenStatusCallback;  // mencetak status login ke Serial

  Firebase.reconnectNetwork(true);
  fbdo.setBSSLBufferSize(4096, 1024);
  fbdo.setResponseSize(2048);
  Firebase.begin(&config, &auth);
#endif
}

void loop() {
#if MODE_KALIBRASI
  float v = avgVolt(PH_PIN);
  int raw = avgRaw(SOIL_PIN);
  Serial.printf("pH: %.3f V (pH hitung %.2f) | soil ADC: %d (%.0f %%)\n", v, phFromVolt(v), raw, soilFromRaw(raw));
  if (oledOk) {
    oled.clearDisplay();
    oled.setCursor(0, 0);
    oled.println("MODE KALIBRASI");
    oled.printf("\npH  : %.3f V\n", v);
    oled.printf("Soil: %d ADC\n", raw);
    oled.display();
  }
  delay(1000);
#else
  ensureWifi();

  unsigned long now = millis();
  if ((long)(now - nextReadMs) < 0) return;  // aman saat millis() kembali ke nol (±49 hari)
  nextReadMs = now + RETRY_MS;               // default: coba lagi 5 detik bila belum terkirim

  float t = dht.readTemperature();
  float h = dht.readHumidity();
  float ph = phFromVolt(avgVolt(PH_PIN));
  float soil = soilFromRaw(avgRaw(SOIL_PIN));
  bool online = WiFi.status() == WL_CONNECTED && Firebase.ready();
  showReadings(t, h, ph, soil, online ? "online" : "offline");  // OLED tetap jalan tanpa internet
  Serial.printf("suhu %.1f C | udara %.0f %% | pH %.2f | tanah %.0f %% | %s\n", t, h, ph, soil,
                online ? "online" : "offline");

  if (isnan(t) || isnan(h)) {
    Serial.println("DHT22 gagal dibaca: data tidak dikirim (cek kabel DATA dan pull-up 10 kOhm).");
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
