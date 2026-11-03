# Revisi Scan: hanya objek padi & ketepatan bounding box (v1.3.1)

Perubahan dibatasi pada pipeline deteksi Scan. Desain UI, fitur lain, database, Riwayat, PHM v4, dan model `.tflite` tidak diubah.

## 1. Penyebab masalah

| Gejala | Penyebab (diukur pada data uji lapangan, `tools/box_gate/hasil_kalibrasi.json`) |
|---|---|
| Beberapa objek terbaca sebagai satu kotak besar | Model YOLO26 diekspor *end-to-end* ("tanpa NMS"). Pada ambang 0,25 model masih mengeluarkan **kotak ganda** untuk objek yang sama dan **kotak kelompok** yang membungkus beberapa bercak. Aplikasi menampilkan semua kotak itu tanpa penyaringan. Pada 336 foto close-up uji: 47 kotak ganda, 5 kotak kelompok, dan 4 kotak kecil di dalam kotak lain, sehingga ada 57 pasangan kotak sekelas yang saling memuat. |
| Kotak "Tungro/Sehat" hampir seukuran layar | Ini **label foto kanopi**, bukan kesalahan koordinat. Data latih Paddy Doctor untuk kelas Sehat dan Tungro diberi satu kotak sebesar gambar, sehingga pada foto sawah model menghasilkan kotak seluas 99 % frame. Plant Health Model membutuhkan kotak ini untuk mengenali foto kanopi. |
| Posisi kotak bisa bergeser dari objek | (a) Di layar hasil, pratinjau kamera tetap bergerak, sementara kotak diam di posisi frame yang tervalidasi. (b) Kamera Android bisa memberi frame analisis dan pratinjau dengan rasio berbeda, misalnya 4:3 dan 3:2, dan kotak dipetakan seolah rasionya sama. |
| Objek bukan padi ikut dianalisis | Model hanya mengenal 5 kelas padi dan **tidak punya kelas "bukan padi"**, sehingga pada benda lain model kadang tetap membuat kotak. Belum ada pemeriksaan apakah kotak itu benar berada di atas tanaman. |

Parsing output model dan skala koordinat sudah benar: Uji Model 10/10 sama dengan Colab. Ambang keyakinan 0,25 tetap dipakai karena PHM v4 dikalibrasi dengan ambang ini.

## 2. Perbaikan

1. **Satu kotak per objek** (`refineDetections`, `lib/ml/detection.dart`):
   - NMS per kelas dengan IoU ≥ 0,5: kotak ganda dibuang, yang keyakinannya tertinggi dipertahankan.
   - Kotak yang memuat dua atau lebih kotak sekelas yang jauh lebih kecil (luas ≤ 50 %, minimal 80 % bagiannya di dalam) dianggap kotak kelompok dan dibuang. Kotak tiap objek tetap ada.
   - Kotak kanopi tidak diubah.
   - Hasilnya, kotak sekelas yang saling memuat turun **dari 57 menjadi 0** (close-up uji) dan **dari 30 menjadi 0** (close-up validasi).
2. **Kotak kanopi tidak lagi digambar sebagai kotak raksasa** (`DetectionPainter`). Kotak ini ditampilkan sebagai label "Kanopi: …" di pojok kiri atas, sehingga tidak menutupi kotak objek lain.
3. **Pemetaan koordinat** (`mapBoxToView`): bila rasio frame analisis berbeda dari rasio pratinjau, kotak dipetakan ke bagian tengah frame yang memang tampil di layar. Bila rasionya sama, posisinya tidak berubah.
4. **Pratinjau dibekukan saat hasil tampil** (`_freezePreview`), lalu dilanjutkan saat Pindai ulang. Dengan begitu kotak tetap berada tepat pada objek yang dianalisis.
5. **Hanya objek padi** (`lib/ml/rice_gate.dart`):
   - Di worker dibuat grid warna tanaman 52 × 52 dari gambar input YOLO.
   - Kotak hanya diterima bila sekitarnya (kotak diperbesar 1,5×, minimal 25 % frame) memuat ≥ 1,5 % sel berwarna tanaman (hijau sampai kuning).
   - Kotak yang tidak lolos tidak dihitung sebagai objek, tidak digambar, dan tidak bisa tervalidasi atau tersimpan.
6. **Pop-up "Arahkan kamera ke arah padi"** di layar Scan:
   - Muncul bila selama 1,5 detik tidak ada objek padi, baik karena tidak ada kotak maupun karena kotaknya berada pada benda bukan tanaman.
   - Hilang otomatis saat padi terdeteksi.
   - Kamera, hitung mundur 60 detik, dan deteksi tetap berjalan; pop-up tidak memblokir layar.
   - Berlaku juga di mode cadangan analisis warna.

## 3. Hasil pengujian

| Uji | Hasil |
|---|---|
| Foto padi uji yang punya kotak model (1.319 gambar) | 100 % tetap dianggap padi, tidak memicu pop-up |
| Akurasi PHM v4 (balanced accuracy) kanopi uji / close-up uji | 88,0 % → 88,0 % / 84,1 % → 84,0 % |
| Gambar bukan tanaman berwarna netral (abu-abu, putih, gelap, biru: dinding, kertas, logam, langit, teks) | 0 % kotak lolos, pop-up muncul |
| Gambar berwarna hangat atau hijau (orang, kucing oranye, kopi, logo) | 45–100 % kotak acak masih lolos (lihat batasan) |
| `test/ml/box_refine_test.dart` | 7 test. Dart dicocokkan dengan referensi Python pada 117 kasus deteksi model asli. Jalankan `flutter test`. |

## 4. Batasan yang perlu diketahui

- **Gerbang "hanya padi" berbasis warna.** Benda bukan padi yang berwarna hijau, kuning, atau jingga (rumput, gulma, tanaman lain, kain hijau, kulit dalam cahaya hangat) masih bisa dianggap padi bila model membuat kotak di atasnya. Penolakan yang benar-benar "hanya padi" membutuhkan **pelatihan ulang YOLO dengan gambar latar bukan padi**, yaitu gambar tanpa label yang dibaca YOLO sebagai *background*. Langkah ini dilakukan di notebook 05; aplikasi tidak perlu diubah lagi.
- **Kotak Sehat/Tungro pada foto sawah tetap satu label kanopi**, bukan kotak per rumpun. Kotak per rumpun membutuhkan anotasi ulang data latih kelas tersebut.
