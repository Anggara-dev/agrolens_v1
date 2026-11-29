# Scan AR versi Unity (Agrolens_AR_PTC)

Proyek Unity di [`unity/Agrolens_AR_PTC`](../unity/Agrolens_AR_PTC) adalah tampilan Scan AR yang lebih kaya untuk aplikasi AgroLens. Proyek ini memakai Unity 2022.3.62f3, AR Foundation 5.2, dan ARCore.

> **Status:** tampilan ini disematkan ke aplikasi lewat paket `flutter_embed_unity`. Tombol **Deteksi** membuka tampilan Unity bila `android/unityLibrary` ikut dibuild, dan memakai Scan AR native ([`SCAN_AR.md`](SCAN_AR.md)) bila tidak. Rinciannya ada di bagian akhir dokumen ini.

**Pembagian peran**
- **Flutter** tetap membuat diagnosis: YOLO26n v3, MobileNetV3 v3.1, dan Plant Health Model v5 yang menghubungkan hasil kamera dengan data IoT dan fase tanaman (`lib/ml/plant_health_model.dart`). Hasil ini juga yang disimpan ke Riwayat.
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
| Bidik pindai | Sudut bidik yang berdenyut dan garis pindai bercahaya. Disembunyikan saat kotak deteksi muncul atau ada kartu label di area bidik. |
| Kotak deteksi | Bingkai sudut berwarna sesuai kelas, dengan label nama penyakit dan persentase. Hanya objek padi dengan keyakinan ≥ 45 % dan isi kotak minimal 25 % berwarna tanaman; kotak dan labelnya dijaga di area kamera (di bawah strip sensor, di atas bilah bawah). |
| Panel analisis | Cincin progres menuju hasil stabil (±1,5 detik) dan 4 tahap: deteksi tanaman, klasifikasi penyakit, validasi sensor IoT, tempel label AR. |
| Label 3D | Kartu yang selalu menghadap kamera: cincin keyakinan, nama penyakit, status, jarak, **saran tindakan utama**, dan **tingkat risiko PHM v5**. Di bawahnya ada tiang dan cincin berdenyut di titik tanaman. Label yang tertutup label lain diringkas, dan kartunya disembunyikan bila tetap banyak tertutup. |
| Lembar detail (label diketuk) | Diagnosis kamera, narasi kamera–sensor, **relasi tiap faktor lingkungan** (mendukung / tidak mendukung / perlu diperhatikan / tidak dapat dinilai), **penyakit lain yang juga terdeteksi kamera**, semua saran bernomor, tombol **Tanya AgroLens**, dan penafian. |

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
| `validated` | `id`, `u`, `v` (titik tanaman 0..1), `seq` (frame yang tervalidasi), `bx1`,`by1`,`bx2`,`by2` (kotak objek 0..1), `label`, `title`, `status`, `level`, `color`, `score` 0..1, `advice[]`, `check` (= `phmCheckJson()` dari hasil PHM v5: `v` verdict, `h` risiko, `s` narasi, `c[]` relasi tiap faktor, `o[]` penyakit lain yang juga terdeteksi kamera: `l`, `sc`, `v`, `h`, `s`), `saved` | Setelah hasil stabil dan tersimpan ke Riwayat |
| `clear` / `pause` / `resume` | — | Perintah |
| `eco` / `normal` | — | Mode hemat saat HP panas atau memori menipis (frame tiap 0,75 detik, 24 fps) / kembali normal (0,3 detik, 30 fps) |
| `lang` | `lang` (`id`/`en`) | Saat Unity siap (sebelum `resume`) dan setiap bahasa aplikasi diganti. Unity (`Loc.SetLang`) menulis ulang HUD, label 3D, dan lembar detail. Teks dari Flutter (`title`, `advice`, `check`, `hint`) sudah dalam bahasa terpilih; label yang sudah tertempel menyimpan teks saat ditempel. |

**Unity → Flutter** (lewat `SendToFlutter.Send` milik flutter_embed_unity, diterima `EmbedUnity(onMessageFromUnity: ...)`)

| `type` | Isi |
|---|---|
| `ready` | Scene siap |
| `frame` | `seq`, `w`, `h`, `t`, `jpg` (JPEG base64, sudah tegak, sisi terpanjang 416 px = ukuran input YOLO). Frame berikutnya baru dikirim setelah `frame_result` dengan `seq` yang sama diterima (batas tunggu 2 detik). |
| `placed` | `id`, `method` (`plane`/`point`/`depth`/`instant`), `distance` |
| `detail` / `ask` | `id` label yang diketuk / tombol Tanya AgroLens |
| `clear`, `close`, `tracking` (`text`) | Tombol bilah bawah, tombol kembali, dan status AR |

Koordinat kotak deteksi dan `u`, `v` mengacu pada gambar tegak yang dikirim Unity. Unity memetakannya ke layar dengan aturan *aspect fill*, sama seperti latar kamera ARCore.

## Penempatan label

Agar label tetap di tanaman yang terdeteksi saat HP digeser atau pengguna berpindah tempat ([`ScanController.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/ScanController.cs)):

1. Unity mencatat posisi kamera untuk setiap `frame` yang dikirim. Label dihitung dari posisi kamera saat frame `seq` itu diambil, bukan saat hasil `validated` tiba (analisis dan validasi butuh ±1,5 detik, HP sering sudah bergeser).
2. Kedalaman tanaman diambil dari titik fitur ARCore (`ARPointCloudManager`) yang jatuh di dalam kotak objek (persentil ke-40, sedikit ke depan dari median agar latar di belakang daun tidak ikut). Bila belum ada, raycast ke bidang atau titik fitur sepanjang garis pandang.
3. Bila keduanya belum ada, Unity menunggu hingga 1,5 detik (titik fitur bertambah saat HP digerakkan pelan). Setelah itu baru dipakai perkiraan dari titik fitur di seluruh layar atau jarak label terakhir.
4. Label diikat ke `ARAnchor` (pada bidang bila kena bidang), sehingga ARCore terus mengoreksi posisinya.
5. Hasil baru yang jatuh di dekat label lama (≤ 25 cm, atau berimpit di layar pada kedalaman serupa) memperbarui label itu, tidak membuat label kembar. Untuk hasil dengan kelas yang sama jangkauannya lebih lebar (40 % lebar layar): satu label per tanaman.
6. Saat pelacakan ARCore hilang (status "Gerakkan HP perlahan"), label disembunyikan dan muncul lagi di tempatnya setelah pelacakan pulih.

Batasan: permukaan polos atau mengilap (layar laptop/HP, dinding putih) hampir tidak punya titik fitur, sehingga label pada gambar padi di layar bisa kurang tepat kedalamannya. Pada tanaman sungguhan, daun bertekstur memberi banyak titik fitur.

## Hanya objek padi

Kotak YOLO baru dianggap objek padi bila sel berwarna tanaman (hijau sampai kuning-coklat) ada di sekitar kotak **dan** mengisi minimal 10 % isi kotak itu sendiri ([`lib/ml/rice_gate.dart`](../lib/ml/rice_gate.dart)). Aturan kedua menolak kotak di area gelap, bingkai layar, atau meja di sebelah tanaman. Aturan ini berlaku untuk tampilan Unity dan Scan AR native. HUD AR hanya menggambar kotak dengan keyakinan ≥ 45 % yang isinya minimal 25 % berwarna tanaman.

## Agar HP tidak panas, macet, atau tertutup paksa

| Langkah | Letak |
|---|---|
| HP dengan RAM < 3 GB (atau low-RAM menurut Android) otomatis memakai Scan AR native yang jauh lebih ringan. | `ArBridge.kt` (`hasUnity`) |
| Model memakai paling banyak 2 thread CPU; inti lain untuk Unity dan ARCore. | `unity_scan_page.dart` |
| Frame dikirim 416 px (sama dengan input YOLO): konversi, JPEG, base64, dan dekode ±2,4× lebih ringan daripada 640 px. Frame baru hanya dikirim setelah frame sebelumnya selesai dianalisis. | `FrameStreamer.cs` |
| Tampilan dikunci 30 fps; render tanpa MSAA, HDR, bayangan, dan depth texture. | `ScanController.cs`, `AgroExport.cs` |
| Suhu HP dicek tiap 5 detik. Status *moderate* atau memori menipis → mode hemat (`eco`). Status *severe* ke atas → analisis dijeda sampai HP dingin. | `unity_scan_page.dart`, `ArBridge.kt` (`deviceState`) |
| Unity dijeda saat Tanya AgroLens dibuka di atas Scan AR, dan saat halaman ditutup. | `unity_scan_page.dart` |

## Penyematan ke aplikasi Flutter

Paket yang dipakai adalah [`flutter_embed_unity`](https://pub.dev/packages/flutter_embed_unity) 2.0.0 beserta `flutter_embed_unity_2022_3_android` (implementasi Android untuk Unity 2022.3). `flutter_unity_widget` tidak dipakai karena versi stabil terakhirnya (2022.2.1, Januari 2024) belum mendukung Android Gradle Plugin 8 ke atas.

**Alur di aplikasi**
1. Tombol **Deteksi** (halaman Scan) memanggil `ArChannel.hasUnity()`. Bila tampilan Unity ikut di APK, yang dibuka [`UnityScanPage`](../lib/features/ar/unity_scan_page.dart); bila tidak, Scan AR native ([`SCAN_AR.md`](SCAN_AR.md)).
2. `UnityScanPage` memeriksa ARCore dan izin kamera, lalu menampilkan `EmbedUnity`.
3. Pesan `frame` dari Unity didekode (JPEG → RGB) dan dianalisis `ScanSession` (YOLO26n + MobileNetV3 + Plant Health Model, CPU paling banyak 2 thread), lalu dibalas `frame_result`.
4. Saat hasil stabil ±1,5 detik: diagnosis PHM v5 (`scanResultOf`, `describeHealth`, `phmCheckJson`), simpan ke Riwayat dengan tanda Scan AR, lalu kirim `validated` ke Unity untuk ditempel sebagai label.
5. Bacaan sensor baru dikirim sebagai `sensor`. Tombol **Tanya AgroLens** di Unity membuka Ask AgroLens, dan tombol kembali menutup halaman (Unity dijeda dulu agar kamera ARCore dilepas).

Format pesan di sisi Flutter ada di [`lib/features/ar/unity_protocol.dart`](../lib/features/ar/unity_protocol.dart) dan diuji di `test/unity_protocol_test.dart`.

**Membuat ulang `android/unityLibrary`**

Folder ini hasil ekspor Unity (±565 MB) dan tidak disimpan di git. Setelah clone, atau setelah tampilan Unity diubah:

1. Buka Unity Hub → Installs → 2022.3.62f3 dan pastikan modul **Android Build Support** (OpenJDK, Android SDK & NDK Tools) terpasang.
2. Buka proyek `unity/Agrolens_AR_PTC`, pilih File → Build Settings → Android → *Switch Platform*.
3. Pilih menu **AgroLens → Ekspor ke Flutter (Android)** dan arahkan ke folder `android/unityLibrary`.

Atau lewat baris perintah (Unity Editor harus ditutup). Ada dua langkah karena pengekspor flutter_embed_unity menutup Unity begitu ekspor selesai; langkah kedua menjalankan penyesuaian AgroLens:

```powershell
& "C:\Program Files\Unity\Hub\Editor\2022.3.62f3-x86_64\Editor\Unity.exe" -batchmode -buildTarget Android -projectPath "unity\Agrolens_AR_PTC" -executeMethod AgroLens.AR.EditorTools.AgroExport.ExportFromCommandLine -exportPath "$PWD\android\unityLibrary" -quit
```

```powershell
& "C:\Program Files\Unity\Hub\Editor\2022.3.62f3-x86_64\Editor\Unity.exe" -batchmode -buildTarget Android -projectPath "unity\Agrolens_AR_PTC" -executeMethod AgroLens.AR.EditorTools.AgroExport.PatchFromCommandLine -exportPath "$PWD\android\unityLibrary" -quit
```

Tanpa folder ini aplikasi tetap bisa dibuild; tombol AR otomatis memakai Scan AR native.

Build pertama setelah ekspor lama karena Gradle mengompilasi kode C++ IL2CPP Unity (di laptop 4 core sekitar 45 menit per arsitektur; build berikutnya memakai cache). Untuk uji di HP 64-bit cukup satu arsitektur:

```powershell
flutter build apk --debug --target-platform android-arm64
```

Tanpa `--target-platform`, armeabi-v7a dan arm64-v8a sama-sama dikompilasi.

**Penyesuaian yang dilakukan skrip ekspor** ([`AgroExport.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Editor/AgroExport.cs))
- Pengaturan Player disamakan dengan aplikasi: minSdk 26, IL2CPP, ARMv7 + ARM64, OpenGL ES 3, dan ARCore *Optional* (manifest `com.google.ar.core = optional`, sama dengan aplikasi).
- `unityLibrary/build.gradle` ditulis ulang untuk Android Gradle Plugin 9 dan Gradle 9 yang dipakai aplikasi. Ekspor asli Unity 2022.3 memakai `exec`, `lintOptions`, `aaptOptions`, dan `packagingOptions` yang sudah tidak tersedia.
- IL2CPP dikompilasi dengan NDK bawaan Unity (r23b), karena NDK aplikasi Flutter lebih baru.
- `arcore_client.aar` (ARCore 1.42) tidak dipakai. Aplikasi sudah memakai `com.google.ar:core:1.45.0` untuk Scan AR native, sehingga kelas ARCore tidak dobel.
- Package manifest `unityandroidpermissions.aar` diganti dari `com.google.ar.core` menjadi `com.unity3d.plugin.permissions`, karena namespace yang sama dengan library ARCore membuat penggabungan manifest gagal.
- Unity tidak memaksa layar penuh.

**Sisi Android aplikasi**
- `android/settings.gradle.kts` dan `android/app/build.gradle.kts` memasukkan `:unityLibrary` hanya bila foldernya ada; `android/build.gradle.kts` menambah repositori `flatDir` ke `unityLibrary/libs`.
- `MainActivity` turunan `FakeUnityPlayerActivity` (dibutuhkan Unity saat memakai ARCore). `android:configChanges` di manifest sudah lengkap.

**Catatan**
- Hanya satu `EmbedUnity` yang dapat tampil sekaligus. Unity tetap berada di memori (dijeda) setelah halaman ditutup.
- Unity tidak berjalan di emulator; uji di HP Android asli dengan ARCore.
