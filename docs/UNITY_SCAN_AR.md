# Scan AR versi Unity (Agrolens_AR_PTC)

Proyek Unity di [`unity/Agrolens_AR_PTC`](../unity/Agrolens_AR_PTC) adalah tampilan Scan AR yang lebih kaya untuk aplikasi AgroLens. Proyek ini memakai Unity 2022.3.62f3, AR Foundation 5.2, dan ARCore.

> **Status:** tampilan sudah selesai dan berjalan dalam mode demo di Unity Editor, tetapi **belum disematkan ke APK**. Tombol **AR** di halaman Scan masih membuka Scan AR native ([`SCAN_AR.md`](SCAN_AR.md)). Langkah penyematan ada di bagian akhir dokumen ini.

**Pembagian peran**
- **Flutter** tetap membuat diagnosis: YOLO26n, MobileNetV3, Plant Health Model, dan validasi sensor IoT (`lib/ml/sensor_validation.dart`). Hasil ini juga yang disimpan ke Riwayat.
- **Unity** hanya menampilkan hasilnya: kamera AR, HUD pindai, kotak deteksi, label 3D yang menempel pada Anchor ARCore, dan lembar detail. Ini sesuai FR-36: AR hanya media visualisasi.

| Menganalisis | Label 3D | Detail (label diketuk) | Kemungkinan penyakit lain |
|---|---|---|---|
| <img src="screenshots/unity_scan_ar_1_menganalisis.jpg" width="180"> | <img src="screenshots/unity_scan_ar_2_label.jpg" width="180"> | <img src="screenshots/unity_scan_ar_3_detail.jpg" width="180"> | <img src="screenshots/unity_scan_ar_4_kemungkinan_lain.jpg" width="180"> |

*Pratinjau dibuat dengan menu **AgroLens → Simpan Pratinjau**. Datanya contoh dari mode demo, bukan hasil scan sungguhan.*

## Isi tampilan

| Bagian | Isi |
|---|---|
| Bilah atas | Tombol kembali, judul, dan status AR (siap / gerakkan HP / kurang cahaya). |
| Data sensor IoT | Suhu, kelembapan udara, kelembapan tanah, pH, serta tanda *live* atau *data terakhir*. |
| Bidik pindai | Sudut bidik yang berdenyut dan garis pindai bercahaya. Disembunyikan saat kotak deteksi muncul. |
| Kotak deteksi | Bingkai sudut berwarna sesuai kelas, dengan label nama penyakit dan persentase. |
| Panel analisis | Cincin progres menuju hasil stabil (±1,5 detik) dan 4 tahap: deteksi tanaman, klasifikasi penyakit, validasi sensor IoT, tempel label AR. |
| Label 3D | Kartu yang selalu menghadap kamera: cincin keyakinan, nama penyakit, status, jarak, **saran tindakan utama**, dan **hasil validasi sensor**. Di bawahnya ada tiang dan cincin berdenyut di titik tanaman. Label yang tertutup label lain diringkas. |
| Lembar detail (label diketuk) | Diagnosis kamera, validasi tiap sensor, penyebab daun menguning, **kemungkinan penyakit lain** (juga terdeteksi kamera, masing-masing divalidasi sensor), semua saran bernomor, tombol **Tanya AgroLens**, dan penafian. |

## Menjalankan di Unity Editor (mode demo)

1. Buka proyek di Unity Hub, lalu pilih menu **AgroLens → Buat Scene Scan AR**. Scene `Assets/AgroLens/Scenes/AgroScanAR.unity` akan dibuat dan dijadikan scene pertama di Build Settings.
2. Tekan **Play**. Tanpa Flutter, tampilan berjalan dalam **mode demo**: foto padi dari `assets/images/rice_close.jpg` jadi latar, lalu tiga contoh hasil (hawar daun bakteri, padi sehat dengan daun menguning karena panas, dan bercak cokelat) dianalisis dan ditempel bergantian.
3. Klik kartu label untuk membuka lembar detail.
4. Gambar pratinjau dapat dibuat lewat **AgroLens → Simpan Pratinjau** dan tersimpan di `unity/Agrolens_AR_PTC/Preview/`.

## Format pesan

**Flutter → Unity**
```dart
sendToUnity('AgroBridge', 'OnFlutterMessage', jsonEncode(msg)); // flutter_embed_unity
```

| `type` | Isi | Kapan dikirim |
|---|---|---|
| `sensor` | `temp`, `hum`, `soil`, `ph` (nilai yang tidak ada dihilangkan), `live`, `time` | Setiap ada bacaan baru |
| `frame_result` | `seq` (dari frame Unity), `boxes[]` (`x1,y1,x2,y2` 0..1, `label`, `conf`), `progress` 0..1, `stage` (`idle`/`detect`/`classify`/`validate`), `hint` | Setelah satu frame dianalisis |
| `validated` | `id`, `u`, `v` (titik tanaman 0..1), `label`, `title`, `status`, `level`, `color`, `score` 0..1, `advice[]`, `check` (= `SensorValidation.toJson()`, termasuk `o[]` = kemungkinan penyakit lain: `l`, `sc`, `v`, `h`, `s`), `saved` | Setelah hasil stabil dan tersimpan ke Riwayat |
| `clear` / `pause` / `resume` | — | Perintah |

**Unity → Flutter** (lewat `SendToFlutter.Send` milik flutter_embed_unity, diterima `EmbedUnity(onMessageFromUnity: ...)`)

| `type` | Isi |
|---|---|
| `ready` | Scene siap |
| `frame` | `seq`, `w`, `h`, `t`, `jpg` (JPEG base64, sudah tegak, sisi terpanjang ±640 px). Frame berikutnya baru dikirim setelah `frame_result` dengan `seq` yang sama diterima (batas tunggu 2 detik). |
| `placed` | `id`, `method` (`plane`/`point`/`depth`/`instant`), `distance` |
| `detail` / `ask` | `id` label yang diketuk / tombol Tanya AgroLens |
| `clear`, `open2d`, `close`, `tracking` (`text`) | Tombol bilah bawah, tombol kembali, dan status AR |

Koordinat kotak deteksi dan `u`, `v` mengacu pada gambar tegak yang dikirim Unity. Unity memetakannya ke layar dengan aturan *aspect fill*, sama seperti latar kamera ARCore.

## Langkah berikutnya: menyematkan ke aplikasi Flutter

Paket yang dipakai adalah [`flutter_embed_unity`](https://pub.dev/packages/flutter_embed_unity) 2.0.0, yang mendukung Flutter 3.35 ke atas dan Unity 2022.3 (untuk Android minimal 2022.3.62f2). `flutter_unity_widget` tidak dipakai karena versi stabil terakhirnya (2022.2.1, Januari 2024) belum mendukung Android Gradle Plugin 8 ke atas. `AgroBridge` mencari `SendToFlutter` (flutter_embed_unity) atau `UnityMessageManager` (flutter_unity_widget) dengan *reflection*, jadi skrip Unity tidak perlu diubah.

**A. Di Unity**
1. Pasang modul **Android Build Support** (beserta OpenJDK dan Android SDK & NDK Tools) untuk Unity 2022.3.62f3 lewat Unity Hub → Installs → ⚙ → Add modules.
2. Impor paket Unity flutter_embed_unity: `flutter_embed_unity_2022_3.unitypackage` dari halaman *Releases* GitHub `learntoflutter/flutter_embed_unity`, atau lewat Package Manager → *Install package from Git URL*. Cukup folder `FlutterEmbed`; folder `Example` tidak perlu.
3. File → Build Settings → Android → *Switch Platform*, lalu centang **Export project**. Pengaturan Player (IL2CPP, ARMv7 + ARM64, Portrait) sudah diisi menu **AgroLens → Buat Scene Scan AR**.
4. Buat folder `android/unityLibrary` di proyek Flutter, lalu pilih **Flutter Embed → Export project to Flutter app** dan arahkan ke folder itu.

**B. Di Flutter**
1. Tambahkan `flutter_embed_unity: ^2.0.0` di `pubspec.yaml`.
2. `android/settings.gradle.kts`: `include(":unityLibrary")` dan `include(":unityLibrary:xrmanifest.androidlib")` (karena memakai XR).
3. `android/app/build.gradle.kts`: `implementation(project(":unityLibrary"))`, dan `ndkVersion` disamakan dengan NDK Unity 2022.3 (`23.1.7779620`).
4. Repositori `flatDir` ke `unityLibrary/libs`, dan `unityStreamingAssets=` di `android/gradle.properties` (nilainya ditulis di log ekspor Unity).
5. `MainActivity` memakai `FakeUnityPlayerActivity` dari flutter_embed_unity (dibutuhkan AR Foundation), dan `android:configChanges` di `AndroidManifest.xml` diisi lengkap.
6. Buat halaman Scan AR Unity yang menampilkan `EmbedUnity`:
   - pesan `frame` didekode (JPEG) lalu dianalisis `ScanSession`, kemudian dibalas `frame_result`;
   - saat hasil tervalidasi, simpan ke Riwayat (tanda Scan AR), lalu kirim `validated` beserta `sensorCheckFor()` dan `combinedAdvice()`;
   - bacaan sensor baru dikirim sebagai `sensor`; `ask` membuka Ask AgroLens, `open2d` dan `close` menutup halaman.
7. Arahkan tombol **AR** ke halaman ini. Scan AR native tetap disimpan sebagai cadangan.

**Hal yang perlu diperiksa saat build**
- Aplikasi memakai Android Gradle Plugin 9.1 dan Gradle 9.3, sedangkan ekspor Unity 2022.3 diuji pada AGP 7.4. `unityLibrary/build.gradle` kemungkinan perlu disesuaikan (mis. `namespace`, blok `aaptOptions`/`lintOptions` yang sudah dihapus di AGP terbaru).
- Aplikasi Flutter juga memakai ARCore (`com.google.ar:core:1.45.0`) untuk Scan AR native. Bila muncul *duplicate class*, samakan versinya atau keluarkan salah satu dari dependensi.
- Hanya satu `EmbedUnity` yang dapat tampil sekaligus, dan Unity tetap berada di memori setelah halaman ditutup.
