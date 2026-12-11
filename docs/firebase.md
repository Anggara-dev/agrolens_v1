# Integrasi Firebase AgroLens

Proyek Firebase: **agrolens-a2723** · Realtime Database region **asia-southeast1**.

Aplikasi Android memakai Firebase Authentication (Email/Password) dan Realtime Database. Versi web tetap memakai akun dan data lokal untuk pratinjau antarmuka.

## Struktur data

```
devices/
  agrolens-01/
    latest:   { temp, hum, ph, soil, ts }     ← ditulis ESP32 setiap pembacaan
    history/
      <pushId>: { temp, hum, ph, soil, ts }   ← ditulis ESP32 (riwayat grafik Monitoring)
    status:   { online, lastSeen }            ← ditulis ESP32 (opsional)
deviceAccounts/
  <uid akun ESP32>: "agrolens-01"             ← diisi manual di Console
userDevices/
  <uid pengguna>/
    agrolens-01: true                         ← diisi manual di Console: akun yang boleh membaca alat ini
users/
  <uid>/
    profile:  { name, email, phone }
    records/<waktu ms>: sesi pemeriksaan + snapshot data sensor + conf/level (skor keyakinan) + model
    notifs/<id>:        notifikasi
    threads/<id>:       percakapan Ask AgroLens
    lands/<id>:         { name, area (ha), location, desc, plant (YYYY-MM-DD) }  ← entitas Lahan (ERD)
    activeLand:         id lahan yang dipakai di Utama/Monitor/Scan
passwordResets/
  <sha256(email)>:      hash kode verifikasi 6 digit, masa berlaku, percobaan  ← hanya Cloud Functions
```

Aplikasi menyinkronkan data `users/<uid>` **per item** (hanya riwayat/notifikasi/chat/lahan yang berubah), bukan menulis ulang seluruh node.

| Field | Tipe | Keterangan |
|---|---|---|
| `temp` | angka | Suhu udara (°C), DHT22 |
| `hum` | angka | Kelembapan udara (%), DHT22 |
| `ph` | angka | pH tanah (0–14) |
| `soil` | angka | Kelembapan tanah (%) |
| `ts` | angka | Waktu pembacaan: epoch **detik** (NTP) atau **milidetik** (`ServerValue.timestamp`) |

Perangkat dianggap **terputus** jika tidak ada data baru selama 60 detik. Karena itu ESP32 sebaiknya mengirim data paling lama setiap 15–30 detik.

## Aturan keamanan

Aturan ada di [`database.rules.json`](../database.rules.json):
- Pengguna hanya bisa membaca dan menulis data miliknya (`users/<uid>`).
- Data perangkat hanya bisa dibaca akun yang dihubungkan ke alat itu di `userDevices` (dan akun ESP32-nya sendiri), dan hanya bisa ditulis oleh akun ESP32 yang terdaftar di `deviceAccounts`. Sebelumnya semua akun yang masuk bisa membaca data alat mana pun. `userDevices` tidak bisa ditulis aplikasi, jadi pengguna tidak bisa menghubungkan dirinya sendiri ke alat orang lain.
- Nilai sensor divalidasi (misalnya pH 0–14, kelembapan 0–100).
- Data lahan divalidasi (nama 1–80 karakter, luas 0–10.000 ha, lokasi ≤ 120, deskripsi ≤ 300).
- Riwayat, notifikasi, dan percakapan dibatasi ukurannya agar satu akun tidak bisa mengisi database dengan teks raksasa: judul riwayat dan notifikasi ≤ 200 karakter, catatan dan saran riwayat ≤ 4.000, isi notifikasi ≤ 2.000, judul percakapan ≤ 1.000 (kolom chat membatasi pertanyaan 1.000 karakter), satu pesan chat ≤ 8.000, paling banyak 1.000 pesan per percakapan. Node lain di bawah `users/<uid>` selain `profile`, `records`, `notifs`, `threads`, `lands`, dan `activeLand` ditolak.
- `passwordResets` tidak bisa dibaca maupun ditulis aplikasi; hanya Cloud Functions (Admin SDK) yang mengaksesnya.

Ada dua cara menerapkannya:
- **Console:** Realtime Database → tab **Rules** → tempel isi file → **Publish**.
- **CLI:** jalankan `firebase deploy --only database` dari folder proyek.

### Menghubungkan akun pengguna ke alat (wajib sebelum aturan `userDevices` di-publish)

Tanpa langkah ini, akun yang belum dihubungkan tidak bisa lagi membaca data sensor, dan aplikasi menampilkan "Akun ini belum terhubung ke alat agrolens-01".

1. Buka **Authentication → Users**, lalu salin **User UID** setiap akun yang boleh melihat alat (akun Anda dan anggota tim).
2. Buka **Realtime Database → Data**. Tambahkan node `userDevices` → child `<UID>` → child `agrolens-01` dengan nilai `true` (boolean, bukan teks).
3. Ulangi untuk setiap akun, lalu publish `database.rules.json`.
4. Akun baru yang mendaftar kemudian juga perlu ditambahkan dengan cara yang sama.

## Menyiapkan akun ESP32

1. Buka **Authentication → Users → Add user**. Buat akun khusus perangkat, misalnya `esp32-agrolens01@agrolens.id`, dengan kata sandi yang kuat.
2. Salin **User UID** akun tersebut.
3. Buka **Realtime Database → Data**. Tambahkan node `deviceAccounts` → child `<UID tadi>` dengan nilai `"agrolens-01"`.
4. Di firmware ESP32 ([`firmware/agrolens_esp32`](../firmware/agrolens_esp32/README.md), library *Firebase ESP Client*), masuk dengan email dan kata sandi akun tersebut lewat bagian PENGATURAN di `agrolens_esp32.ino`. Isi API key dari `android/app/google-services.json` dan database URL `https://agrolens-a2723-default-rtdb.asia-southeast1.firebasedatabase.app`.

Contoh data yang dikirim ESP32 ke `devices/agrolens-01/latest` (dan juga di-*push* ke `history`):

```json
{ "temp": 28.4, "hum": 74, "ph": 6.4, "soil": 62, "ts": { ".sv": "timestamp" } }
```

## Uji coba tanpa ESP32

Di **Realtime Database → Data**, buat node berikut secara manual:

```
devices/agrolens-01/latest = { "temp": 28, "hum": 74, "ph": 5.2, "soil": 62 }
```

Kalau `ts` tidak diisi, aplikasi memakai waktu data diterima. Data tampil sebagai terkini selama 60 detik, lalu berubah menjadi "belum diperbarui". Ubah salah satu nilai di Console untuk mengirim pembacaan baru. Nilai pH 5,2 di contoh ini akan memicu notifikasi "di bawah batas ideal".

## Masuk dengan Google

Kode memakai `google_sign_in` 7 + `FirebaseAuth.signInWithCredential`. Client ID dibaca otomatis dari `google-services.json` (`default_web_client_id`). Agar berfungsi:

1. **Authentication → Sign-in method → Add new provider → Google**, aktifkan, isi *support email*, lalu Save.
2. **Project settings → Your apps → Android (com.kelompok404.agrolens) → Add fingerprint**, lalu tambahkan SHA-1 dan SHA-256 dari keystore yang dipakai untuk build. Untuk debug keystore, ambil dengan:
   ```bash
   keytool -list -v -keystore "%USERPROFILE%\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
   ```
   Build rilis (APK atau Play Store) memakai keystore lain, jadi SHA-1 keystore rilis juga harus ditambahkan. Cara membuat keystore rilis ada di [`rilis_android.md`](rilis_android.md).
3. Unduh ulang `google-services.json` atau jalankan ulang `flutterfire configure`. File baru harus berisi `oauth_client` dengan `client_type: 3`; kalau tidak ada, login Google gagal dengan pesan "belum dikonfigurasi".

## Belum dikonfigurasi

- **iOS dan web:** jalankan ulang `flutterfire configure --platforms=android,ios,web` jika diperlukan.
