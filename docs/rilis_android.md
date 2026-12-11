# Menandatangani APK rilis AgroLens

APK rilis ditandatangani **kunci rilis** bila file `android/key.properties` ada. Bila file itu belum ada, build rilis tetap jalan dengan **kunci debug**, dan Gradle menampilkan peringatan `android/key.properties tidak ada, APK rilis ditandatangani kunci DEBUG`.

APK berkunci debug cukup untuk uji di HP sendiri, tetapi tidak layak dibagikan:

- Kunci debug berbeda di tiap komputer, jadi APK dari laptop lain tidak bisa memperbarui aplikasi yang sudah terpasang (harus hapus dulu, dan data lokal ikut terhapus).
- Play Store menolak APK atau AAB berkunci debug.

## Langkah (sekali saja, oleh pengelola proyek)

1. Buat keystore di luar folder proyek, lalu jawab pertanyaannya dan isi kata sandi sendiri:

   ```powershell
   keytool -genkey -v -keystore "$env:USERPROFILE\agrolens-release.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias agrolens
   ```

2. Buat file `android/key.properties`. File ini sudah diabaikan git (`android/.gitignore`) dan **jangan di-commit**.

   ```properties
   storePassword=<kata sandi keystore>
   keyPassword=<kata sandi kunci>
   keyAlias=agrolens
   storeFile=C:/Users/<nama>/agrolens-release.jks
   ```

   Gunakan garis miring `/` pada `storeFile`.

3. Daftarkan sidik jari kunci rilis di Firebase. Tanpa langkah ini, **Masuk dengan Google** gagal pada APK rilis.

   ```powershell
   keytool -list -v -keystore "$env:USERPROFILE\agrolens-release.jks" -alias agrolens
   ```

   Salin SHA-1 dan SHA-256 ke **Firebase Console → Project settings → Your apps → Android → Add fingerprint**. Lalu unduh ulang `google-services.json` (lihat [`firebase.md`](firebase.md#masuk-dengan-google)).

4. Build APK rilis:

   ```powershell
   flutter build apk --release
   ```

## Menyimpan keystore

- Simpan cadangan file `.jks` dan kata sandinya di tempat aman (misalnya pengelola sandi). Bila keystore hilang, pembaruan aplikasi tidak bisa ditandatangani dengan kunci yang sama.
- Jangan unggah `.jks` atau `key.properties` ke repositori, grup chat, atau Google Drive bersama.
