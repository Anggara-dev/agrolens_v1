# Scan AR versi Unity (Agrolens_AR_PTC)

Proyek Unity di [`unity/Agrolens_AR_PTC`](../unity/Agrolens_AR_PTC) adalah tampilan Scan AR yang lebih kaya untuk aplikasi AgroLens. Proyek ini memakai Unity 2022.3.62f3, AR Foundation 5.2, dan ARCore.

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
unityWidgetController.postMessage('AgroBridge', 'OnFlutterMessage', jsonEncode(msg));
```

| `type` | Isi | Kapan dikirim |
|---|---|---|
| `sensor` | `temp`, `hum`, `soil`, `ph` (nilai yang tidak ada dihilangkan), `live`, `time` | Setiap ada bacaan baru |
| `frame_result` | `seq` (dari frame Unity), `boxes[]` (`x1,y1,x2,y2` 0..1, `label`, `conf`), `progress` 0..1, `stage` (`idle`/`detect`/`classify`/`validate`), `hint` | Setelah satu frame dianalisis |
| `validated` | `id`, `u`, `v` (titik tanaman 0..1), `label`, `title`, `status`, `level`, `color`, `score` 0..1, `advice[]`, `check` (= `SensorValidation.toJson()`, termasuk `o[]` = kemungkinan penyakit lain: `l`, `sc`, `v`, `h`, `s`), `saved` | Setelah hasil stabil dan tersimpan ke Riwayat |
| `clear` / `pause` / `resume` | — | Perintah |

**Unity → Flutter** (lewat `UnityMessageManager` milik flutter_unity_widget, `onUnityMessage`)

| `type` | Isi |
|---|---|
| `ready` | Scene siap |
| `frame` | `seq`, `w`, `h`, `t`, `jpg` (JPEG base64, sudah tegak, sisi terpanjang ±640 px). Frame berikutnya baru dikirim setelah `frame_result` dengan `seq` yang sama diterima (batas tunggu 2 detik). |
| `placed` | `id`, `method` (`plane`/`point`/`depth`/`instant`), `distance` |
| `detail` / `ask` | `id` label yang diketuk / tombol Tanya AgroLens |
| `clear`, `open2d`, `close`, `tracking` (`text`) | Tombol bilah bawah, tombol kembali, dan status AR |

Koordinat kotak deteksi dan `u`, `v` mengacu pada gambar tegak yang dikirim Unity. Unity memetakannya ke layar dengan aturan *aspect fill*, sama seperti latar kamera ARCore.

## Langkah berikutnya: menyambungkan ke aplikasi Flutter

1. Impor paket Unity dari flutter_unity_widget (`fuw-2022.3.x.unitypackage`) ke proyek ini. `AgroBridge` otomatis memakai `UnityMessageManager` bila ada.
2. Ekspor proyek lewat menu **Flutter → Export Android** ke `android/unityLibrary`, lalu tambahkan dependensi `flutter_unity_widget` di `pubspec.yaml`.
3. Di Flutter, buat halaman yang menampilkan `UnityWidget`:
   - pesan `frame` didekode menjadi gambar lalu dianalisis `ScanSession`;
   - balas dengan `frame_result`;
   - saat hasil tervalidasi, simpan ke Riwayat lalu kirim `validated` beserta `sensorCheckFor()` dan `combinedAdvice()`.
4. Periksa bentrok ARCore: aplikasi Flutter sudah memakai ARCore lewat plugin Kotlin (Scan AR saat ini), sehingga versi `com.google.ar:core` di kedua sisi harus sama.
