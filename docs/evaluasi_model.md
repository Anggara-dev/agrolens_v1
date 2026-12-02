# Evaluasi Model AgroLens (SRS NFR-03, NFR-04)

> **Catatan (Nov 2026):** aplikasi kini memakai YOLO26n v3 (`agrolens_yolo26n_v3.tflite`), MobileNetV3 v3.1 (`agrolens_cnn_v31.tflite`), dan Plant Health Model v5. Angka di bawah masih milik versi sebelumnya (YOLO v2, CNN v1, PHM v4). Metrik versi baru perlu diisi dari notebook pelatihan v3/v3.1. Yang sudah terbukti: **Uji Model AI** di HP uji (Infinix X6833B, 30 Nov 2026) memberi 10/10 sampel golden cocok dengan Colab untuk `yolo26n_v3` + `mobilenetv3_v31`, rata-rata 370 ms/frame (pra-proses 46 · YOLO 237 · CNN 87 ms, CPU 4 thread).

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

**Model v3 (YOLO26n v3 + MobileNetV3 v3.1), 30 Nov 2026, Infinix X6833B**, Akun → Model AI → Benchmark Model AI, 10 sampel golden:

| Konfigurasi | Pra-proses | YOLO | CNN | Cocok dengan Colab |
|---|---|---|---|---|
| **CPU 1 thread (tercepat, dipakai `model_info.json` dan awal Scan AR)** | **42 ms** | **192 ms** | **31 ms** | **10/10** |
| CPU 2 thread | 52 ms | 214 ms | 127 ms | 10/10 |
| CPU 4 thread (dipakai sebelumnya) | 54 ms | 274 ms | 116 ms | 10/10 |
| CPU 6 thread | 46 ms | 318 ms | 111 ms | 10/10 |
| XNNPACK 2 / 4 thread | — | — | — | aplikasi tertutup (`std::overflow_error: __next_prime overflow` saat membuat interpreter) |

GPU dan NNAPI tidak diuji ulang (sakelar berisiko dimatikan). XNNPACK kini dianggap berisiko dan hanya diuji bila pengguna mengaktifkan sakelar **Uji juga XNNPACK, GPU & NNAPI**.

**Model v2/v1 (pengukuran lama):**

Halaman Benchmark (kini di aplikasi utama: **Akun → Model AI → Benchmark Model AI**; angka di bawah diukur dengan model v2/v1), 10 sampel golden, semua konfigurasi cocok 10/10 dengan Colab:

| Konfigurasi | Pra-proses | YOLO | CNN |
|---|---|---|---|
| CPU 1 thread | 68 ms | 369 ms | 72 ms |
| CPU 4 thread | 116 ms | 556 ms | 135 ms |
| NNAPI | 84 ms | 438 ms | 104 ms |
| GPU | 106 ms | 129 ms | 36 ms |
| **GPU fp16 (dipakai)** | **93 ms** | **77 ms** | **20 ms** |

Dengan `gpu_fp16`, satu frame sekitar 190 ms (±5 fps); Uji Model 10/10 rata-rata 175 ms/frame. XNNPACK membuat aplikasi tertutup di HP uji sehingga tidak dipakai. Ukuran model yang ikut APK: YOLO 9,8 MB + CNN 6,0 MB.

## 6. Uji sampel golden model v3 dan perbaikan fusi PHM v5.1 (Des 2026)

Keputusan PHM v5 dihitung ulang dari keluaran referensi Colab untuk YOLO26n v3 + MobileNetV3 v3.1 pada 10 sampel golden (`assets/golden/golden.json`):

| Sampel | Label benar | YOLO v3 | CNN v3.1 | PHM v5 | PHM v5.1 |
|---|---|---|---|---|---|
| 00 | Blast | 6 kotak, tertinggi 0,39 | Blast 1,00 | K3 dugaan | **K1 indikasi** (dikuatkan CNN) |
| 01 | Blight | 0,65 | Blight 1,00 | K3 dugaan | **K1 indikasi** (dikuatkan CNN) |
| 02 | Brown Spot | 0,72 | Brown Spot 1,00 | K1 indikasi | K1 indikasi |
| 03 | Tungro | tidak ada | Blast 0,62 | K6 tidak pasti | K6 tidak pasti |
| 04 | Sehat | tidak ada | Sehat 1,00 | K4 tampak sehat | K4 tampak sehat |
| 05–07, 09 (foto sawah) | Blight, Blast, Brown Spot, Tungro | tidak ada | benar, 0,93–1,00 | K5 dugaan | K5 dugaan (kini ditempel di Scan AR) |
| 08 (foto sawah) | Sehat | Tungro 0,71 | Sehat 0,99 | **K2 dugaan Tungro** (alarm palsu) | **K7 belum dapat dipastikan** (model bertentangan) |

Perubahan aplikasi:
- **Veto CNN** (`cnnHealthyVeto` 0,95): kotak penyakit yang lemah (< 0,80, paling banyak 2 kotak) yang berlawanan dengan CNN yang sangat yakin sehat menjadi *belum dapat dipastikan*, bukan *dugaan*, sehingga tidak tersimpan ke Riwayat.
- **Dikuatkan CNN** (`cnnConfirm` 0,95): kotak YOLO 0,35–0,70 yang disepakati CNN ≥ 0,95 pada penyakit yang sama menjadi *indikasi*, dengan keyakinan rata-rata keduanya. Tanpa aturan ini, blas hampir tidak pernah tervalidasi karena keyakinan YOLO untuk bercak kecil jarang > 0,45 (batas skor validator).
- **K5 di Scan AR**: dugaan dari klasifikasi seluruh gambar (tanpa kotak YOLO) tidak lagi dibuang, tetapi ditempel di tengah layar seperti K4.
- **Gerbang kualitas frame**: frame saat gambar bergerak > 40°/detik (putar + geser kamera) atau gelap tidak dianalisis; saat HP panas (status 3) analisis diperlambat, bukan dijeda (`lib/ml/frame_quality.dart`).

Ambang 0,95 dan 0,80 dipilih dari sampel golden dan belum dikalibrasi pada set uji. PHM v5/v5.1 dan model v3/v3.1 **belum dievaluasi** pada set uji; angka di bagian 1–3 masih milik versi lama.

### Kelemahan yang ditemukan dan saran

**Model**
- YOLO v3 tidak membuat kotak pada 4 dari 5 foto sawah Paddy Doctor yang dikenali benar oleh CNN, dan membuat kotak Tungro palsu pada foto sehat. Kotak kanopi Sehat/Tungro dari v2 tidak muncul lagi.
- Bercak kecil lemah sejak v2 (recall Blast 0,59, Brown Spot 0,52, mAP50-95 0,19–0,23). Saran: latih pada ukuran 640, atau periksa potongan gambar saat HP diam.
- Keyakinan model tidak dikalibrasi; ambang 0,35/0,50/0,70 sama untuk semua kelas. Saran: kalibrasi (*temperature scaling*) dan ambang per kelas dari set validasi.
- Tidak ada kelas "lainnya/bukan padi": penyakit lain, kekurangan hara, daun menua, dan gulma dipaksa masuk ke 5 kelas. Saran: kelas atau gambar latar "lainnya" dan deteksi di luar sebaran (*out-of-distribution*).
- CNN mengklasifikasi seluruh frame, bukan isi kotak YOLO. Saran: CNN kedua yang mengklasifikasi potongan kotak, agar "kedua model sepakat" membandingkan objek yang sama.

**Dataset**
- Hanya 5 dari 10 kelas Paddy Doctor yang dipakai (hawar daun bergaris, hawar malai, sundep, hispa, dan *downy mildew* tidak ada). Hama juga tidak ada (wereng/daun terbakar, penggerek batang, hispa).
- Anotasi tidak seragam: Blast dan Brown Spot per bercak, sedangkan Sehat dan Tungro satu kotak seluas gambar. Saran: YOLO khusus bercak, sedangkan Tungro dan Sehat ditangani klasifikasi.
- Tidak seimbang: set uji close-up hanya berisi 4 daun sehat (Blight 135), dan set uji CNN hanya 30 Blight.
- Ada risiko kebocoran data: nama file `…_orig_…` dan `…_rotated_…` menunjukkan versi asli dan versi diputar dari gambar yang sama. Pembagian data latih/validasi/uji harus dikelompokkan per gambar asli.
- Belum ada foto dari kamera HP di sawah Indonesia (varietas lokal, berbagai fase dan cahaya), padi menguning, kekurangan hara, maupun gambar latar bukan padi.

**Evaluasi**: buat skrip evaluasi PHM v5.1 utuh (YOLO + CNN + aturan fusi) pada set uji, dan tambahkan set uji kecil dari kamera HP di lapangan.

## Batasan data

- Dataset belum memuat padi fase pemasakan/menguning; daun menguning menjelang panen bisa terbaca Tungro dengan keyakinan rendah.
- Pemandangan hijau yang bukan padi belum diuji.
