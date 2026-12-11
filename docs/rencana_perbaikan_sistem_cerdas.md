# Rencana Perbaikan Sistem Cerdas AgroLens

Status per 10 Desember 2026. Model di aplikasi: YOLO26n v3 + MobileNetV3 v3.1, Plant Health Model (PHM) v5.2, dan NLP Ask AgroLens. Rincian bukti ada di [evaluasi_model.md](evaluasi_model.md).

**Kesimpulan singkat.** Kode Sistem Cerdas sudah benar: model di HP memberi angka yang identik dengan Colab, urutan label benar, dan orientasi gambar sudah diperbaiki. Masalah yang tersisa ada di tiga hal:
1. akurasi model yang dipakai sekarang belum diukur;
2. aplikasi belum diuji di kondisi nyata (tanaman asli, sensor IoT);
3. data latih belum mewakili foto dari kamera HP.

## 1. Ringkasan masalah

| No | Masalah | Bukti | Bagian yang diperbaiki | Penanggung jawab |
|---|---|---|---|---|
| M1 | Akurasi model yang dipakai sekarang belum diukur | Angka di evaluasi_model.md bagian 1–3 masih milik YOLO v2, CNN v1, dan PHM v4 | Evaluasi | Aplikasi |
| M2 | Belum diuji di kondisi nyata | Semua uji di HP lewat layar laptop; PHM belum pernah diuji dengan data sensor 24 jam | Uji lapangan | Aplikasi |
| M3 | CNN condong ke Hawar Daun Bakteri pada foto kamera HP | Daun sehat terbaca Hawar 0,93–0,99; Tungro terbaca Hawar 0,89–1,00 (bagian 10) | Data latih CNN | Tim dataset |
| M4 | Tungro sulit dikenali | 12 dari 26 kasus belum terbaca; YOLO hampir tidak pernah memberi kotak Tungro (bagian 9) | Data Tungro jarak dekat | Tim dataset |
| M5 | Bercak kecil sering terlewat | Recall Blas 0,59 dan Bercak Cokelat 0,52; Bercak Cokelat kelas terlemah | YOLO | Tim dataset |
| M6 | Nilai uji tinggi belum menjamin hasil di lapangan | CNN v4 bagus di set uji tetapi salah dengan yakin di foto luar; ada file `_orig_`/`_rotated_` dari gambar yang sama | Pembagian data dan set uji | Tim dataset |
| M7 | Tidak ada kelas "lainnya", keyakinan belum dikalibrasi | Gulma, daun tua, dan kekurangan hara dipaksa masuk 5 kelas; ±10 ambang PHM masih "rancangan" | Model dan PHM | Keduanya |
| M8 | Foto berisi lebih dari satu penyakit tidak terdeteksi lengkap | 0 % pada 20 foto asli berisi ≥ 2 penyakit | Anotasi data | Tim dataset |
| M9 | Uji NLP terlalu mudah dan dokumennya usang | Validasi silang 0,755 vs held-out 0,988; `nlp.md` masih menulis keyakinan tidak tersimpan di Riwayat | NLP | Aplikasi |

## 2. Sudah dikerjakan

- [x] Frame ke model tegak (`FrameStreamer.cs`, MirrorX); kotak dan label AR jatuh di bercak yang benar.
- [x] Frame dianalisis ±3,2 per detik (sebelumnya ±0,5).
- [x] CNN hanya melihat area tanaman (`plantCropRect`): hasil benar 10 → 31 dari 40 frame.
- [x] Pengaman salah baca PHM v5.2: K5 ketat 0,95, tukar bercak Blas ↔ Bercak Cokelat, "kemungkinan penyakit lain".
- [x] Risiko selaras dengan keyakinan, dicek untuk keempat penyakit; alasan risiko dan jawaban chat diperbaiki.

## 3. Langkah perbaikan

Tahap 1, 2, dan 7 bisa dimulai sekarang. Tahap 3–4 dikerjakan tim dataset. Tahap 5 menunggu tahap 4, dan tahap 6 menunggu tahap 5.

### Tahap 1. Ukur kondisi sekarang (aplikasi, prioritas tertinggi) — M1

- [ ] **1.1** Buat skrip evaluasi yang memakai `evaluatePlantHealth` dari aplikasi, bukan aturan ringkas Colab. Jalankan pada foto uji di laptop: 10 sampel golden dan foto IRRI/Bugwood di `gambar_uji_penyakit`.
- [ ] **1.2** Jalankan skrip yang sama di Colab pada set uji lengkap (2.299 gambar).
- [ ] **1.3** Isi ulang evaluasi_model.md bagian 1–3: akurasi, confusion matrix per penyakit, dan persen "belum dapat dipastikan".

Selesai bila: ada angka resmi untuk YOLO v3 + CNN v3.1 + PHM v5.2 yang bisa dipakai di laporan (NFR-03).

### Tahap 2. Uji di kondisi nyata (aplikasi) — M2

- [ ] **2.1** Uji ulang per penyakit di HP dengan build uji (`AGRO_SCAN_LOG`), memakai daun asli atau foto cetak, bukan layar. Baterai ≥ 30 % dan HP tidak sedang dicas (HP panas memperlambat YOLO ±10 kali).
- [ ] **2.2** Uji IoT: ESP32 menyala ≥ 18 jam, lalu scan. Periksa bahwa faktor lingkungan tampil dan dapat menaikkan risiko.
- [ ] **2.3** Simpan frame hasil uji beserta label sebenarnya, lalu serahkan ke tim dataset sebagai bahan tahap 3.2.

Selesai bila: tabel hasil per penyakit dari HP terisi di evaluasi_model.md bagian 10.

### Tahap 3. Perbaiki data latih (tim dataset) — M3, M4, M6, M7, M8

- [ ] **3.1** Bagi data latih/validasi/uji **per gambar asli**, agar versi asli dan versi diputar dari gambar yang sama tidak terpisah ke dua set.
- [ ] **3.2** Tambahkan foto dari kamera HP: daun sehat, Tungro jarak dekat, dan Bercak Cokelat, termasuk frame dari tahap 2.3.
- [ ] **3.3** Tambahkan kelas atau gambar latar "lainnya": gulma, daun menua, kekurangan hara, dan objek bukan padi.
- [ ] **3.4** Beri kotak untuk setiap penyakit pada gambar yang berisi lebih dari satu penyakit.
- [ ] **3.5** Tetapkan set uji luar yang tidak pernah dipakai melatih: 42 foto IRRI ditambah foto HP.

### Tahap 4. Latih ulang model (tim dataset) — M4, M5, M7

- [ ] **4.1** Lanjutkan YOLO v4 dari `last.pt` sampai epoch 60. Coba ukuran gambar 640 untuk bercak kecil.
- [ ] **4.2** Latih CNN v4b dengan data tahap 3. CNN v4 tidak dipakai karena salah dengan sangat yakin pada foto luar.
- [ ] **4.3** Kalibrasi keyakinan (*temperature scaling*) dan tentukan ambang per kelas dari data validasi.

### Tahap 5. Gerbang pemasangan model (bersama)

Model baru hanya dipasang bila lolos semua syarat berikut:
- diagonal confusion matrix tiap kelas tidak lebih rendah dari v3;
- pada set uji luar, hasil salah tidak lebih banyak dari v3 (0 dari 42) dan hasil benar tidak lebih sedikit (29 dari 42);
- waktu proses di HP uji tidak lebih lambat dari model sekarang.

- [ ] **5.1** Salin model ke `assets/models/`, ubah `model_info.json`, buat ulang `assets/golden/golden.json`, sesuaikan `test/ml/golden_phm_test.dart`, lalu jalankan `flutter test`.
- [ ] **5.2** Ulangi tahap 1 dan 2.1 dengan model baru.

### Tahap 6. Kalibrasi PHM (aplikasi, setelah model baru) — M7

- [ ] **6.1** Tinjau ambang "rancangan" dengan data tahap 1–2: `cnnDiseaseMin` 0,85, `cnnDiseaseStrictMin` 0,95, `cnnHealthyVeto` 0,95, `minPlantCoverage` 0,15, jumlah bercak 3/10, dan tanah kering 70 %.
- [ ] **6.2** Tinjau aturan K5 (penyakit hanya dari CNN). Bila CNN baru masih condong ke Hawar, pertimbangkan syarat kotak YOLO untuk Hawar, dengan menyesuaikan sampel golden 05.
- [ ] **6.3** (Opsional) Tambahkan isian petani "wereng hijau terlihat di lahan" sebagai faktor kedua risiko Tungro.

### Tahap 7. NLP Ask AgroLens (aplikasi, dapat paralel) — M9

- [ ] **7.1** Perbarui `docs/nlp.md`: tingkat keyakinan kini tersimpan di Riwayat, dan cantumkan sumber pengetahuan Tungro.
- [ ] **7.2** Kumpulkan ±50 pertanyaan asli dari petani atau teman sebagai set uji baru, lalu ukur ulang.
- [ ] **7.3** Tambahkan contoh kalimat untuk intent yang paling sering salah di set uji baru.

## 4. Catatan

- Model dan dataset v4 di `agrolens_v4_colab` hanya pembanding. Model itu tidak dipasang ke aplikasi sebelum lolos tahap 5.
- Aturan K5 sengaja belum diubah, karena sampel golden 05–07 dan 09 memang diharapkan K5.
- Untuk menilai akurasi, jangan memakai foto di layar: moiré dan warna layar membuat CNN condong ke Hawar.
