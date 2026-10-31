# Evaluasi Model AgroLens (SRS NFR-03, NFR-04)

Ringkasan metrik model yang dipakai aplikasi versi 1.3.0: YOLO26n v2 (`assets/models/yolo/agrolens_yolo26n_v2.tflite`), MobileNetV3 v1 (`assets/models/cnn/agrolens_cnn_v1.tflite`), Plant Health Model v4 (`lib/ml/plant_health_model.dart`), dan NLP Ask AgroLens. Semua angka diambil dari keluaran notebook Colab dan skrip evaluasi project, bukan perkiraan.

## 1. YOLO26n v2: deteksi gejala (notebook 05/06)

Set uji YOLO v2 (1.544 gambar, 2.816 objek), model `.tflite`:

| Kelas | Precision | Recall | mAP50 | mAP50-95 |
|---|---|---|---|---|
| Blast | 0,722 | 0,592 | 0,618 | 0,232 |
| Blight (hawar daun bakteri) | 0,797 | 0,552 | 0,626 | 0,407 |
| Brown Spot (bercak cokelat) | 0,694 | 0,517 | 0,543 | 0,190 |
| Healthy | 0,970 | 0,987 | 0,987 | 0,899 |
| Tungro | 0,989 | 0,990 | 0,994 | 0,783 |
| **Semua** | **0,834** | **0,727** | **0,753** | **0,502** |

Hanya foto lapangan (512 gambar): P 0,812 · R 0,718 · mAP50 0,737. Tingkat gambar pada foto lapangan Paddy Doctor: akurasi YOLO saja naik dari 3,5 % (v1) menjadi 50,9 % (v2), dan foto non-hawar yang terbaca hawar turun dari 5,4 % menjadi 0 %.

## 2. MobileNetV3 v1: klasifikasi kondisi (notebook CNN)

Set uji Paddy Doctor (344 gambar): akurasi 0,884 · precision makro 0,870 · recall makro 0,886 · F1 makro 0,876.

| Kelas | Precision | Recall | F1 | Jumlah |
|---|---|---|---|---|
| bacterial_leaf_blight | 0,771 | 0,900 | 0,831 | 30 |
| blast | 0,910 | 0,884 | 0,897 | 69 |
| brown_spot | 0,797 | 0,855 | 0,825 | 69 |
| normal | 0,930 | 0,952 | 0,941 | 84 |
| tungro | 0,939 | 0,837 | 0,885 | 92 |

## 3. Plant Health Model v4: keputusan akhir yang ditampilkan aplikasi

Dihitung dengan implementasi referensi yang identik dengan Dart (test vector `test/vectors/flutter_vectors.json` → `plant_health`), pada foto uji Paddy Doctor yang tidak dipakai melatih YOLO untuk kelas penyakit. "Tidak pasti" dihitung sebagai salah.

**Foto sawah (kanopi), 344 gambar.** Akurasi 0,890 · balanced accuracy 0,880 · 99,1 % gambar diputuskan.

| Kelas | Precision | Recall | F1 | Jumlah | Tidak pasti |
|---|---|---|---|---|---|
| Blast | 0,924 | 0,884 | 0,904 | 69 | 1 |
| Blight | 0,862 | 0,833 | 0,847 | 30 | 0 |
| Brown Spot | 0,853 | 0,841 | 0,847 | 69 | 1 |
| Healthy | 0,952 | 0,952 | 0,952 | 84 | 1 |
| Tungro | 0,872 | 0,891 | 0,882 | 92 | 0 |

**Close-up daun, 336 gambar.** Akurasi 0,801 · balanced accuracy 0,841 (kelas ≥ 20 sampel) · 84,2 % diputuskan · akurasi pada yang diputuskan 0,951.

| Kelas | Precision | Recall | F1 | Jumlah | Tidak pasti |
|---|---|---|---|---|---|
| Blast | 0,896 | 0,870 | 0,882 | 69 | 6 |
| Blight | 1,000 | 0,607 | 0,756 | 135 | 47 |
| Brown Spot | 0,851 | 0,889 | 0,870 | 45 | 0 |
| Healthy | 1,000 | 1,000 | 1,000 | 4 | 0 |
| Tungro | 1,000 | 1,000 | 1,000 | 83 | 0 |

Recall Blight close-up rendah karena 47 gambar dinyatakan "tidak pasti", bukan salah label (precision 1,000).

## 4. NLP Ask AgroLens (`tools/nlp/hasil_evaluasi.json`)

| Ukuran | Nilai |
|---|---|
| Akurasi validasi silang 5-fold (428 kalimat, 14 intent) | 0,755 |
| Akurasi held-out (85 kalimat) | 0,988 |
| F1 makro held-out | 0,990 |
| Pertanyaan di luar topik yang ditolak (15 kalimat) | 1,000 |

## 5. Kinerja di HP uji (NFR-04, NFR-22)

Halaman Benchmark di aplikasi demo (`lib/main_scan_demo.dart`), 10 sampel golden, semua konfigurasi cocok 10/10 dengan Colab:

| Konfigurasi | Pra-proses | YOLO | CNN |
|---|---|---|---|
| CPU 1 thread | 68 ms | 369 ms | 72 ms |
| CPU 4 thread | 116 ms | 556 ms | 135 ms |
| NNAPI | 84 ms | 438 ms | 104 ms |
| GPU | 106 ms | 129 ms | 36 ms |
| **GPU fp16 (dipakai)** | **93 ms** | **77 ms** | **20 ms** |

Dengan `gpu_fp16`, satu frame sekitar 190 ms (±5 fps); Uji Model 10/10 rata-rata 175 ms/frame. XNNPACK membuat aplikasi tertutup di HP uji sehingga tidak dipakai. Ukuran model yang ikut APK: YOLO 9,8 MB + CNN 6,0 MB.

## Batasan data

- Dataset belum memuat padi fase pemasakan/menguning; daun menguning menjelang panen bisa terbaca Tungro dengan keyakinan rendah.
- Pemandangan hijau yang bukan padi belum diuji.
