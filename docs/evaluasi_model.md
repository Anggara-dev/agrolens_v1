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
- **Kotak lemah tidak membungkam CNN** (revisi 2 Des 2026): kotak YOLO < 0,35 dengan CNN penyakit ≥ 0,85 kini menjadi K5 (*dugaan*), dan dengan CNN sehat ≥ 0,95 menjadi K4; sebelumnya selalu K7. Kotak 0,35–0,50 (paling banyak 2) dengan CNN ≥ 0,95 pada penyakit lain memakai penyakit dari CNN, dan kotaknya disebut *juga terdeteksi*. Aturan ini memakai ambang yang sudah ada.
- **Validator** (`scan_validator.dart`): hasil *indikasi* dan *dugaan* pada penyakit yang sama dihitung satu hasil, sehingga skor yang naik-turun di sekitar ambang tidak mengulang validasi; validasi hanya dipicu frame yang sesuai hasil stabil. Bila CNN sepakat, skor kestabilan = rata-rata kedua model (skor yang ditampilkan tidak berubah).
- Simulasi aturan (bukan uji model: skor buatan, derau ±0,05, 3 fps, 6 detik, 100 ulangan per titik), persen hasil yang tervalidasi benar, sebelum → sesudah: YOLO 0,32 + CNN 0,95: 0 → 100; YOLO 0,42 + CNN 0,92: 5 → 100; YOLO 0,65 + CNN 0,95: 24 → 100; YOLO 0,70 + CNN 0,75: 27 → 100. Tanpa kotak dan CNN < 0,85 tetap tidak didiagnosis.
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

## 7. Audit pipeline Scan AR (3 Des 2026)

**Pembacaan model.** Model v3 + v3.1 dijalankan ulang di laptop dengan LiteRT 2.4.1. Pra-proses memakai port Python dari `frame_preprocess.dart` (resize *stretch* rata-rata kotak, YOLO NCHW ÷255, CNN NHWC 0..255). Hasilnya 10/10 sampel golden identik dengan Colab:
- checksum tensor input sama;
- kotak dan keyakinan YOLO berselisih 0,0000;
- probabilitas CNN berselisih 0,0000.

Dengan demikian berkas model, bentuk tensor (`[1,3,416,416]` → `[1,300,6]`; `[1,224,224,3]` → `[1,5]`), normalisasi, dan urutan label YOLO maupun CNN (`to_yolo`) sudah benar.

**Bug yang ditemukan: posisi kotak dan label di Scan AR.** Unity memetakan koordinat gambar CPU ARCore (yang dianalisis model) ke layar dengan anggapan gambar itu memenuhi layar seperti latar kamera (*aspect fill*). Di HP uji, gambar CPU ternyata mencakup bidang pandang yang lebih sempit. Akibatnya:
- Kotak dan label tampil ±1,3–1,6 kali lebih jauh dari tengah layar daripada bercaknya, misalnya label Blas di pojok foto, bukan di bercak.
- Bagian gambar yang dianggap "tampak di layar" (`detectionsInView`) terlalu sempit, sehingga bercak di tepi layar yang sebenarnya terlihat ikut dibuang.

Buktinya: YOLO dijalankan pada screenshot yang disusun ulang menjadi frame tanpa pergeseran. Kotak Blast (0,76 / 0,55 / 0,32) jatuh tepat di bercak, sedangkan di aplikasi kotak yang sama tampil di tepi foto.

Perbaikan (`CameraImageMap.cs`):
- Titik gambar dipetakan lewat intrinsik gambar CPU dan matriks proyeksi kamera AR.
- Bila bidang pandangnya sama, hasilnya identik dengan cara lama (diuji di Editor).
- Lihat [UNITY_SCAN_AR.md](UNITY_SCAN_AR.md).

**Catatan uji dengan foto di layar monitor.** Pada gambar blas yang difoto dari layar laptop, CNN memilih Blight (0,87–0,92), sedangkan YOLO memilih Blast. Hasilnya menjadi K3 *dugaan*, bukan *indikasi*. Ini kelemahan model terhadap moiré dan warna layar, bukan bug. Untuk menilai akurasi, uji pada daun sungguhan atau foto cetak.

## 8. Risiko PHM selaras dengan tingkat keyakinan (v5.2, 3 Des 2026)

**Masalah.** Lembar detail Scan AR menampilkan "Blas · Indikasi · keyakinan 76% (tinggi) · Risiko sedang". Penyebabnya, skor risiko lama hanya melihat istilah hasil (indikasi = 2, dugaan = 1) dan tidak memakai tingkat keyakinan. Tanpa data sensor, indikasi selalu berisiko *sedang* dan dugaan selalu *rendah*, setinggi apa pun keyakinannya. Hal ini berlaku untuk keempat penyakit.

**Aturan baru** (`evaluatePlantHealth`, bagian 7), sama untuk Blas, Hawar Daun Bakteri, Bercak Coklat, dan Tungro:

| Hasil kamera | Keyakinan tinggi (≥ 70%) | Keyakinan sedang (50–69%) | Keyakinan rendah (< 50%) |
|---|---|---|---|
| Indikasi (kedua model sepakat) | Tinggi | Sedang | Rendah |
| Dugaan (belum dikonfirmasi kedua model) | Sedang* | Sedang | Rendah |

\* Dugaan dibatasi paling tinggi *sedang* karena kedua model belum sepakat. Alasan ini ditulis di narasi dan di lembar detail.

- **Faktor pendukung:** lingkungan (1 faktor = 1 poin, ≥ 2 faktor = 2 poin), fase rentan (1 poin), dan bercak banyak (1 poin).
- **Skor:** dasar (rendah 0 / sedang 2 / tinggi 4) + min(poin, 2). Hasilnya ≥ 4 tinggi, ≥ 2 sedang, selain itu rendah.
- **Akibatnya:**
  - Risiko tidak pernah lebih rendah daripada dasar keyakinannya.
  - Faktor lapangan menaikkan risiko paling banyak satu tingkat, dan hanya bila ada ≥ 2 poin. Contohnya, dugaan dengan keyakinan rendah tidak bisa langsung menjadi risiko tinggi.
  - Data sensor yang usang atau tidak relevan tetap tidak menambah risiko.

**Contoh setelah perbaikan:**
- Kasus layar (YOLO 0,57 dikuatkan CNN 0,95, keyakinan 76%) → risiko **tinggi**.
- Contoh A matriks (blas 0,92 + 1 faktor lingkungan) → tinggi, skor 5.
- Tungro dugaan 0,62 di fase vegetatif → sedang.

**Tampilan:**
- Tingkat keyakinan dinilai dari persen bulat yang ditampilkan, dan Unity menerima skor yang sudah dibulatkan. Jadi skor 0,695 tampil "70% (tinggi)", bukan "70% (sedang)". Batasnya: ≥ 70% tinggi, 50–69% sedang, < 50% rendah.
- Pesan `validated` membawa `riskWhy` (`riskWhyText`). Lembar detail Unity menampilkannya di bawah baris risiko, misalnya "Karena indikasi (kedua model sepakat) dengan keyakinan tinggi."
- Riwayat lama tetap menyimpan risiko versi lama.

**Uji:** `test/ml/plant_health_test.dart` grup *risiko selaras dengan tingkat keyakinan* memeriksa kisi 4 penyakit × kelas CNN × skor × sensor × fase. Hasilnya: risiko ≥ dasar keyakinan, ≤ dasar + 1, dan indikasi berkeyakinan tinggi selalu berisiko tinggi.

## 9. Uji salah baca per penyakit dan pengaman PHM (5 Des 2026)

**Data uji.** Uji memakai 10 sampel golden dari dataset latih/uji, ditambah 21 foto asli dari luar dataset: IRRI Rice Knowledge Bank dan Bugwood/LSU, masing-masing diuji sebagai gambar penuh dan potongan 3:4 seperti frame kamera. Totalnya 52 kasus. Model dijalankan dengan LiteRT (identik dengan Dart), lalu hasilnya dinilai oleh `evaluatePlantHealth` yang dipakai aplikasi.

**Kesesuaian label.** Urutan label YOLO dan CNN serta pemetaan `to_yolo` sudah benar, dan 10/10 sampel golden identik dengan Colab. Kesalahan bukan berasal dari label yang tertukar. Dataset lengkap ada di Colab/Drive dan tidak diaudit di laptop.

**Salah baca yang ditemukan (sebelum perbaikan, 5 dari 52 kasus):**
- **Daun Tungro → "Dugaan Blas".** CNN memberi Blas 0,87–0,88 tanpa satu pun kotak YOLO. Dari 4 foto Tungro IRRI, CNN condong ke Blas (0,58–0,88), dan YOLO hampir tidak pernah memberi kotak Tungro. Tungro juga bisa tertukar dengan Hawar Daun Bakteri karena sama-sama daun menguning.
- **Bercak Coklat → "Dugaan Blas".** YOLO memberi 4 kotak Blas lemah (0,25–0,47), sedangkan CNN Bercak Coklat 0,99. Kotak lemah menang karena jumlahnya lebih dari 2.

**Pengaman PHM v5.2** (`PlantHealthConfig`):

| Aturan | Nilai | Tujuan |
|---|---|---|
| `cnnDiseaseStrictMin` | 0,95 | Blas, Bercak Coklat, atau HDB yang hanya dibaca CNN (tanpa kotak YOLO) harus hampir pasti. Tungro tetap memakai `cnnDiseaseMin` 0,85 karena YOLO tidak mendeteksi Tungro. |
| Tukar bercak Blas ↔ Bercak Coklat | — | Kotak lemah (< 0,50) kalah dari CNN ≥ 0,95 pada penyakit bercak lain, berapa pun jumlah kotaknya. Pasangan lain tetap dibatasi paling banyak 2 kotak. |
| `cnnAltMin` | 0,20 | Penyakit lain dengan peluang CNN ≥ 20% disebut di "Kemungkinan penyakit lain", misalnya Tungro di samping HDB. |

**Hasil setelah perbaikan (52 kasus):**

| Penyakit | Benar | Belum dapat dipastikan | Salah |
|---|---|---|---|
| Blas | 12 | 0 | 0 |
| Hawar Daun Bakteri | 12 | 0 | 0 |
| Bercak Coklat | 10 | 2 | 0 |
| Tungro | 2 | 12 | 0 |
| Sehat (golden) | 1 | 1 | 0 |

Tidak ada hasil benar yang berubah. Tungro yang tidak dikenali kini tampil "belum dapat dipastikan", bukan penyakit yang salah. Pengenalan Tungro baru bisa diperbaiki dengan melatih ulang model. Sarannya: tambahkan foto daun Tungro jarak dekat dari kamera HP, karena data Tungro Paddy Doctor sebagian besar foto kanopi. Ukur juga matriks kebingungan Tungro–HDB–Blas pada set uji.

Uji unit ada di `test/ml/plant_health_test.dart`, grup *pengaman salah baca*.

## 10. Uji Scan AR di HP lewat layar laptop (10 Des 2026)

**Cara uji.** Build uji `AGRO_SCAN_LOG` (lihat `docs/UNITY_SCAN_AR.md`) dipasang di Infinix X6833B. Kamera HP diarahkan ke layar laptop yang menampilkan foto padi dari luar dataset (IRRI, Bugwood, Groth, JIRCAS, dan foto daun sehat), diganti satu per satu. Setiap frame yang dianalisis dicatat bersama JPEG-nya, lalu 107 frame dihitung ulang di laptop dengan LiteRT. Hasilnya identik dengan aplikasi; sampel golden juga identik dengan Colab.

**Hasil tervalidasi di HP sebelum perbaikan:**

| Foto | Hasil | Benar? |
|---|---|---|
| Blas IRRI (2 foto) | K3/K2 dugaan Blas 65–84 % | ya |
| Hawar Daun Bakteri IRRI, Bugwood | K1 indikasi Hawar 71–81 % | ya |
| Bercak Coklat IRRI (2 kali) | K5 dugaan Hawar 99–100 % | **salah** |
| Bercak Coklat Bugwood | tidak tervalidasi ±40 detik | – |
| Bercak Coklat Groth | K2 dugaan Blas 73 % (YOLO, sama seperti di laptop) | salah |
| Tungro daun, Tungro rumpun | K5 dugaan Hawar 99–100 % | **salah** |
| Tungro lahan | tidak tervalidasi | – |
| Daun sehat | K5 dugaan Hawar 96 % | **salah** (alarm palsu) |
| Blas IRRI (ulang) | K3 dugaan Blas 51 %, K1 indikasi Blas 70 % | ya |

**Masalah yang ditemukan dan perbaikannya:**

1. **Gambar ke model terbalik 180°** (`FrameStreamer.cs`, `MirrorY` → `MirrorX`). Kotak dan label AR juga tertempel di titik cerminnya. Contoh di screenshot: penanda Blas jatuh di bercak lain di sisi berseberangan. Dengan frame yang ditegakkan, YOLO menemukan kotak Bercak Coklat pada 9 dari 13 frame Bercak Coklat IRRI. Sebelumnya hanya 2 frame, dan 7 frame tanpa kotak sama sekali.
2. **Analisis hanya ±0,5 frame/detik** karena Unity tidak pernah mendengar balasan `frame_result`, sehingga setiap frame menunggu batas 2 detik (`FrameStreamer.ListenForResults`).
3. **CNN terseret latar bukan tanaman** (bingkai layar, keyboard). Kini CNN melihat potongan area tanaman (`plantCropRect`). Pada 40 frame uji, hasil benar naik dari 10 menjadi 31, dan salah dengan yakin turun dari 16 menjadi 0. Pada frame Bercak Coklat IRRI, CNN potongan menjawab Bercak Coklat di 11 dari 13 frame; CNN seluruh frame menjawab Hawar di 13 dari 13.
4. **HP panas (status 3) saat dicas.** Satu YOLO ±3 detik, padahal saat HP dingin ±0,3 detik. Untuk uji, jangan mengecas HP.

**Diperiksa di HP dengan build perbaikan (10 Des 2026):**
- Frame yang dikirim Unity sudah tegak.
- Frame mengalir ±3,2 per detik, sesuai jeda 0,3 detik. Sebelumnya paling banyak ±0,5 per detik.
- Uji ketahanan ±4 jam (20.000+ frame, kamera menghadap layar laptop yang gelap) berjalan tanpa crash. Frame gelap dilewati, dan frame tanpa tanaman (YouTube) tidak diberi label.

Catatan: HP uji memakai batas waktu layar "tidak pernah". Karena itu Scan AR yang ditinggal terus menyalakan kamera, dan baterai turun 37 % → 8 % walau tersambung USB laptop.

Uji ulang per penyakit dengan build ini belum dilakukan.

**Hitung ulang 107 frame: orientasi asli (terbalik) vs tegak, CNN seluruh frame vs potongan** (jumlah frame per jawaban teratas):

| Foto | n | CNN tegak, seluruh frame | CNN tegak, potongan | YOLO tegak |
|---|---|---|---|---|
| Blas IRRI | 38 | Hawar 23, Blas 15 | Hawar 19, Blas 17 | Blas 27 |
| Hawar IRRI + Bugwood | 9 | Hawar 7, Sehat 2 | Hawar 8, Blas 1 | Hawar 7 |
| Bercak Coklat IRRI | 13 | Hawar 12 | **Bercak Coklat 11** | **Bercak Coklat 9** |
| Bercak Coklat Bugwood | 12 | Hawar 7, Sehat 5 | Bercak Coklat 9 | tanpa kotak 7 |
| Tungro (daun, rumpun, lahan) | 26 | Hawar 17, Sehat 6 | Bercak Coklat 12, Hawar 10, Tungro 3 | tanpa kotak 25 |
| Daun sehat | 5 | Hawar 5 | Hawar 4 | tanpa kotak 3 |

**Kelemahan yang tersisa (model, bukan kode aplikasi).** Pada foto yang difoto ulang dari layar, CNN condong ke Hawar Daun Bakteri: daun sehat terbaca Hawar 0,93–0,99, dan daun Tungro Hawar 0,89–1,00. Ini terjadi walau frame sudah tegak dan dipotong, dan tanpa satu pun kotak YOLO. Kecondongan yang sama sudah terlihat sejak v5.2 (lihat bagian 9). Karena keyakinannya ≥ 0,95, PHM tetap memberi **K5 "dugaan Hawar"**.

Aturan K5 tidak diubah:

- Sampel golden 05 (HDB), 06 (Blas), 07 (Bercak Coklat), dan 09 (Tungro) adalah foto lapangan Paddy Doctor yang memang diharapkan K5 tanpa kotak YOLO.
- Mewajibkan kotak YOLO untuk Hawar akan membuat golden 05 gagal.

Penyebab yang paling mungkin adalah pergeseran domain dari layar: moiré, pantulan, dan warna layar. Sarannya untuk pemilik dataset:

- tambahkan foto daun sehat dan Tungro dari kamera HP, termasuk frame dari aplikasi ini, ke data latih CNN;
- ukur matriks kebingungan Sehat/Tungro ↔ Hawar pada foto kamera HP;
- untuk uji aplikasi, pakai tanaman asli atau foto cetak, bukan layar.

## 11. Pemeriksaan tingkat risiko per penyakit (10 Des 2026)

**Yang diperiksa:** aturan risiko PHM v5.2 (bagian 8), kartu dan lembar detail Scan AR, log hasil dari HP, dan jawaban Ask AgroLens tentang risiko.

**Hasil dari HP (sesi 1, 12 hasil tervalidasi).** Semuanya sesuai dengan tabel di bagian 8:

| Hasil | Contoh | Risiko |
|---|---|---|
| Indikasi, keyakinan ≥ 70% | Blas 70% dan 82%, HDB 71% dan 81% | tinggi |
| Dugaan dari YOLO | Blas 51–84% | sedang |
| Dugaan dari CNN saja (K5) | HDB 96–100% | sedang |

Label Scan AR selalu membawa risiko rendah, sedang, atau tinggi. Hasil "belum dapat dipastikan" tidak pernah divalidasi (`scan_validator.dart`), jadi label "Risiko belum dinilai" tidak muncul di AR.

**Simulasi semua kombinasi** (4 penyakit × 7 jenis hasil × 3 keadaan sensor × 5 fase). Untuk setiap penyakit risikonya selalu rendah, sedang, atau tinggi; risiko tidak pernah turun saat bukti bertambah. Faktor lapangan yang bisa menaikkan risiko berbeda per penyakit:

| Penyakit | Faktor yang menambah poin | Poin maksimal | Bisa naik satu tingkat? |
|---|---|---|---|
| Blas | BL-01 kelembapan dan suhu, BL-02 tanah mengering, BL-03 fase reproduktif, bercak banyak | 2 | Ya |
| Hawar Daun Bakteri | HD-01 suhu dan kelembapan, HD-03 fase vegetatif/reproduktif | 2 | Ya, bila keduanya mendukung |
| Bercak Cokelat | BC-01 kelembapan dan suhu, BC-02 tanah mengering, bercak banyak (BC-05 hanya "perlu diperhatikan") | 2 | Ya |
| Tungro | TG-02 fase vegetatif (sensor tidak berkaitan) | 1 | Tidak |

**Perbaikan:**
- **Alasan risiko.** Satu poin pendukung tidak mengubah tingkat, tetapi tetap ditulis sebagai alasan. Akibatnya kalimat "Risiko sedang karena …, fase vegetatif rentan" terbaca seolah fase itu yang membuat risikonya sedang. Sekarang alasan ditutup dengan "1 faktor pendukung belum cukup untuk menaikkan tingkat risiko (perlu 2)" atau "sehingga risiko naik satu tingkat dari sedang".
- **Ask AgroLens.** Jawaban pertanyaan risiko dulu menulis "Scan terakhir terindikasi …" juga untuk hasil dugaan, dan tidak menyebut tingkat risiko dari hasil scan. Sekarang hasil dugaan ditulis "menunjukkan dugaan …", lalu disusul "Tingkat risiko pada hasil scan itu: sedang." (`ScanFacts.risk`). Referensi Python `tools/nlp/nlp_reference.py` ikut diubah, dan vektor uji tetap sama.

**Tidak diubah (keputusan tim).** Risiko Tungro hanya mengikuti keyakinan kamera, karena faktor lapangannya hanya fase vegetatif (1 poin). Hal ini sesuai Contoh C matriks relasi: tungro dugaan di fase vegetatif berisiko sedang. Bila tim ingin tungro di fase vegetatif berisiko tinggi, TG-02 dapat diberi 2 poin.

**Uji:** `test/ml/plant_health_test.dart` (*alasan risiko menjelaskan apakah faktor pendukung menaikkan tingkat*) dan `test/nlp/nlp_test.dart` (*jawaban risiko menyebut tingkat risiko hasil scan*).

## Batasan data

- Dataset belum memuat padi fase pemasakan/menguning; daun menguning menjelang panen bisa terbaca Tungro dengan keyakinan rendah.
- Pemandangan hijau yang bukan padi belum diuji.
