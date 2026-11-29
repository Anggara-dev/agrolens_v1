# Scan AR (ARCore)

Bagian dari aplikasi utama (branch `main`) · Kebutuhan: FR-33, FR-34, FR-35, FR-36, NFR-13

## Yang dibuat

- **Kamera AR**: kamera dipegang ARCore (Kotlin) dan ditampilkan di Flutter sebagai PlatformView.
  - Kode: `android/.../ar/ArScanView.kt` dan `BackgroundRenderer.kt`.
- **Model AI tidak diubah**: gambar kamera ARCore (YUV) dikirim ke Dart paling cepat tiap 150 ms; kecepatan nyata dibatasi lama analisis (±1–2 frame/detik di HP uji).
  - Gambar dianalisis dengan YOLO, CNN, dan Plant Health Model yang sama dengan tampilan Unity.
- **Label menempel di tanaman**: setelah hasil stabil ±1,5 detik, ARCore memasang **Anchor** di tengah kotak deteksi.
  - Label digambar di posisi Anchor dan tetap di tanaman saat HP digeser (FR-35).
  - Titik dicari berurutan: Depth, titik fitur, lalu *Instant Placement* (perkiraan jarak 0,6 m).
- **HP tanpa ARCore**: mendapat pesan bahwa Scan membutuhkan ARCore dan tombol **Kembali** (Scan 2D sudah dihapus).
- **Pintu masuk**: tombol **Deteksi** langsung membuka Scan AR. Halaman native ini dipakai bila tampilan Unity tidak ikut di APK, RAM HP < 3 GB, atau dipilih lewat tombol **Scan AR ringan** saat Unity lambat dimuat.

## Cara menguji di HP

1. Pastikan HP ada di daftar perangkat ARCore: https://developers.google.com/ar/devices
2. Jalankan aplikasi:

   ```bash
   flutter run
   ```

3. Buka **Scan**, lalu tekan **AR**. Jika diminta, pasang *Google Play Services for AR* dari Play Store.
4. Gerakkan HP perlahan ke kiri dan kanan sampai status berubah menjadi "AR aktif".
5. Arahkan ke daun padi dan tahan ±1,5 detik. Label akan menempel.
6. **Uji FR-35**: geser HP ke samping, lalu kembalikan. Label harus tetap di tanaman yang sama.

## Yang perlu dicatat saat uji

| Hal | Catatan |
|---|---|
| Model HP dan versi Android | |
| Depth: ya / tidak (tertulis di panel bawah) | |
| Cara label ditempel (kedalaman / titik fitur / perkiraan jarak) | |
| Apakah label tetap di tanaman saat HP digeser? | |
| fps model di mode AR | |
| Error yang muncul (teks merah "ARCore: …") | |

## Batasan

- Model berjalan di CPU biasa (TFLite bawaan), bukan GPU atau XNNPack: delegate GPU macet bila GPU sedang dipakai ARCore, dan XNNPack membuat aplikasi tertutup. Deteksi bidang dimatikan agar CPU tidak direbut ARCore. Jumlah thread tercepat diukur lalu disimpan (tombol **Ukur ulang** untuk mengulang).
- Kecepatan di HP uji ±1–2 frame/detik, jadi label menempel setelah HP ditahan beberapa detik. HP yang panas atau sedang dicas lebih lambat.
- Gambar CPU ARCore berukuran 640×480, lebih kecil dari gambar kamera penuh. Akurasi model perlu dibandingkan.
- Hasil AI datang ±200–300 ms setelah gambar diambil. Jika HP bergerak cepat, posisi label bisa sedikit meleset.
