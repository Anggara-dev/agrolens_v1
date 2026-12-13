# Scan AR versi Unity (Agrolens_AR_PTC)

Proyek Unity di [`unity/Agrolens_AR_PTC`](../unity/Agrolens_AR_PTC) adalah tampilan Scan AR yang lebih kaya untuk aplikasi AgroLens. Proyek ini memakai Unity 2022.3.62f3, AR Foundation 5.2, dan ARCore.

> **Status:** tampilan ini disematkan ke aplikasi lewat paket `flutter_embed_unity`. Tombol **Deteksi** selalu membuka tampilan Unity; Scan AR native (Kotlin + label Flutter) sudah dihapus. Rinciannya ada di bagian akhir dokumen ini.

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
| Bidik pindai | Sudut bidik yang berdenyut dan garis pindai bercahaya. Disembunyikan saat kotak deteksi muncul atau ada kartu label di area bidik. |
| Titik pelacakan | Titik fitur ARCore yang sedang tampak digambar sebagai titik hijau berkilau di permukaan daun, tanda AR sedang membaca kedalaman tanaman. Tampil hanya saat analisis berjalan, dan meredup bila sudah ada label. |
| Kotak deteksi | Bingkai sudut berwarna sesuai kelas, dengan label nama penyakit dan persentase. Kotak bergerak halus mengikuti hasil frame berikutnya, dan saat pertama muncul "mengunci" ke tanaman (sedikit lebih besar lalu mengecil). Hanya objek padi dengan keyakinan ≥ 45 % dan isi kotak minimal 25 % berwarna tanaman; kotak dan labelnya dijaga di area kamera (di bawah bilah atas, di atas bilah bawah). |
| Panel analisis | Cincin progres menuju hasil stabil (±1,5 detik) dengan pendar yang berdenyut selama analisis, dan keterangan tahap yang sedang berjalan (mis. "Memastikan hasil stabil…"). Data sensor IoT tidak ditampilkan di layar Scan AR; validasinya tetap ada di label dan lembar detail. |
| Berhenti setelah hasil | Begitu hasil tervalidasi tiba, identifikasi berhenti seperti tombol jeda: gambar kamera tidak lagi dikirim ke model, kotak deteksi dihapus dan tidak muncul lagi, sehingga yang tampak hanya label AR dan kartu hasil. Tombol tengah berubah menjadi ▶ dengan petunjuk "Identifikasi selesai · ketuk tombol tengah untuk scan lagi"; ketuk untuk memindai tanaman berikutnya (`ScanController.StopAfterResult`). Kotak deteksi juga dihapus saat lembar detail dibuka. |
| Label 3D | Kartu yang selalu menghadap kamera: cincin keyakinan, nama penyakit, status, jarak, **saran tindakan utama**, dan **tingkat risiko PHM v5**. Di bawahnya ada tiang dan cincin berdenyut di titik tanaman; saat label ditempel atau diperbarui muncul gelombang cincin. Label yang tertutup label lain diringkas, dan kartunya disembunyikan bila tetap banyak tertutup. |
| Lembar detail (label diketuk) | Diagnosis kamera, narasi kamera–sensor, **relasi tiap faktor lingkungan** (mendukung / tidak mendukung / perlu diperhatikan / tidak dapat dinilai), **penyakit lain yang juga terdeteksi kamera**, semua saran bernomor, tombol **Tanya AgroLens**, dan penafian. |

## Menjalankan di Unity Editor (mode demo)

1. Buka proyek di Unity Hub, lalu pilih menu **AgroLens → Buat Scene Scan AR**. Scene `Assets/AgroLens/Scenes/AgroScanAR.unity` akan dibuat dan dijadikan scene pertama di Build Settings.
2. Tekan **Play**. Tanpa Flutter, tampilan berjalan dalam **mode demo**: foto padi dari `assets/images/rice_close.jpg` jadi latar, lalu tiga contoh hasil (hawar daun bakteri, padi sehat dengan daun menguning karena panas, dan bercak cokelat) dianalisis dan ditempel bergantian. Seperti di HP, analisis berhenti setiap kali label ditempel; klik tombol tengah untuk contoh berikutnya.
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
| `validated` | `id`, `u`, `v` (titik tanaman 0..1), `seq` (frame yang tervalidasi), `bx1`,`by1`,`bx2`,`by2` (kotak objek 0..1), `label`, `title`, `status`, `term`, `risk`, `riskWhy` (alasan tingkat risiko, tampil di lembar detail), `level`, `color`, `score` 0..1, `advice[]`, `check` (= `phmCheckJson()` dari hasil PHM v5: `v` verdict, `h` risiko, `s` narasi, `c[]` relasi tiap faktor, `o[]` penyakit lain yang juga terdeteksi kamera: `l`, `sc`, `v`, `h`, `s`), `saved` | Setelah hasil stabil dan tersimpan ke Riwayat |
| `clear` / `pause` / `resume` | — | Perintah |
| `eco` / `normal` | — | Mode hemat saat HP panas atau memori menipis (frame tiap 0,75 detik, 24 fps) / kembali normal (0,3 detik, 30 fps) |
| `lang` | `lang` (`id`/`en`) | Saat Unity siap (sebelum `resume`) dan setiap bahasa aplikasi diganti. Unity (`Loc.SetLang`) menulis ulang HUD, label 3D, dan lembar detail. Teks dari Flutter (`title`, `advice`, `check`, `hint`) sudah dalam bahasa terpilih; label yang sudah tertempel menyimpan teks saat ditempel. |

**Unity → Flutter** (lewat `SendToFlutter.Send` milik flutter_embed_unity, diterima `EmbedUnity(onMessageFromUnity: ...)`)

| `type` | Isi |
|---|---|
| `ready` | Scene siap |
| `frame` | `seq`, `w`, `h`, `t`, `jpg` (JPEG base64, sudah tegak, sisi terpanjang ≤ 640 px: gambar CPU ARCore 640 × 480 dikirim utuh), `vx1`, `vy1`, `vx2`, `vy2` (bagian gambar 0..1 yang tampak di layar), `motion` (kecepatan gerak gambar, derajat/detik: putar kamera + geser kamera dilihat dari tanaman sejauh ±0,5 m). Frame berikutnya baru dikirim setelah `frame_result` dengan `seq` yang sama diterima (batas tunggu 2 detik). Thread utama Unity hanya mengambil gambar CPU ARCore; putar gambar, JPEG, base64, dan JSON dikerjakan di thread latar (`FrameStreamer.EncodeFrame`) agar tampilan kamera tidak tersendat. |
| `placed` | `id`, `method` (`plane`/`point`/`depth`/`instant`), `distance` |
| `detail` / `ask` | `id` label yang diketuk / tombol Tanya AgroLens |
| `clear`, `close`, `tracking` (`text`) | Tombol bilah bawah, tombol kembali, dan status AR |

Koordinat kotak deteksi dan `u`, `v` mengacu pada gambar tegak yang dikirim Unity. Unity memetakannya ke layar lewat **intrinsik gambar CPU ARCore** (`ARCameraManager.TryGetIntrinsics`: titik gambar → arah pandang kamera) dan matriks proyeksi kamera AR, yaitu matriks yang sama dengan yang dipakai latar kamera (`CameraImageMap`). Gambar CPU tidak selalu mencakup bidang pandang yang sama dengan latar kamera di layar. Di HP uji (3 Des 2026), anggapan lama *aspect fill* membuat kotak dan label tampil ±1,3–1,6 kali lebih jauh dari tengah layar daripada bercaknya, misalnya di pojok foto. Uji ulang YOLO di laptop pada screenshot menunjukkan bahwa tanpa pergeseran itu, kotak Blast jatuh tepat di bercak. Bila intrinsik tidak tersedia atau rasionya tidak sama dengan gambar CPU, *aspect fill* tetap dipakai. Bila bidang pandangnya sama, kedua cara memberi posisi yang identik (diuji di Editor). Panel diagnostik (ketuk status AR 5 kali) menampilkan intrinsik dan `skala lama`, yaitu berapa kali lebih jauh kotak tampil dengan cara lama; 1,00 berarti tidak ada pergeseran.

**Hanya yang tampak di layar.** Latar kamera memenuhi layar, sehingga sebagian gambar CPU (umumnya sisi kiri dan kanan) tidak terlihat pengguna. Gambar tetap dikirim utuh agar rasio input model tidak berubah, tetapi Unity menyertakan bagian yang tampak (`vx1`..`vy2`). Bagian itu dihitung dengan memetakan keempat sudut layar ke gambar (`CameraImageMap.VisibleImageRect`), atau dengan `FrameStreamer.VisibleFraction` bila tanpa intrinsik. `ScanSession` hanya memakai deteksi yang pusatnya di bagian itu (`detectionsInView`), sehingga kotak, diagnosis, Riwayat, dan label hanya untuk tanaman yang terlihat.

**Gerbang kualitas frame** ([`frame_quality.dart`](../lib/ml/frame_quality.dart)). Frame yang diambil saat gambar bergerak lebih cepat dari 40°/detik (gambar buram karena gerak) atau terlalu gelap (luma rata-rata < 40) tidak dianalisis. HUD menampilkan "Tahan HP tetap diam" atau "Cahaya kurang", dan kotak lama tidak ditampilkan. Kecepatan gerak diambil dari pelacakan AR (`FrameStreamer.ImageMotion`): kecepatan putar kamera ditambah kecepatan geser kamera yang diubah ke derajat dengan anggapan tanaman berjarak ±0,5 m. Geser ikut dihitung karena pada uji di HP kecepatan putar tertinggi yang tercatat hanya 26°/detik, sehingga gerbang tidak pernah terpicu; kemungkinan HP lebih banyak digeser daripada diputar. Keburaman gambar pada uji itu tidak diukur, dan ambang 40°/detik dengan hitungan baru belum diuji di HP. Ketajaman gambar sengaja tidak dipakai: variansi Laplacian sangat bergantung pada isi gambar (daun close-up yang tajam bernilai 73, foto sawah yang diburamkan masih 285 pada sampel golden), sehingga tidak ada satu ambang yang andal. Melewati frame seperti itu juga menghemat CPU.

## Penempatan label

Agar label tetap di tanaman yang terdeteksi saat HP digeser atau pengguna berpindah tempat ([`ScanController.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/ScanController.cs)):

1. Unity mencatat posisi kamera untuk setiap `frame` yang dikirim. Label dihitung dari posisi kamera saat frame `seq` itu diambil, bukan saat hasil `validated` tiba (analisis dan validasi butuh ±1,5 detik, HP sering sudah bergeser).
2. Kedalaman tanaman diambil dari titik fitur ARCore (`ARPointCloudManager`) yang jatuh di dalam kotak objek. Titik fitur dikumpulkan selama ±3 detik terakhir (id titik yang sama diperbarui, bukan hanya titik frame itu), lalu dipilih **kelompok titik terdekat yang cukup padat** (minimal seperempat titik, beda kedalaman < 25 %). Daun di depan menang atas latar di belakangnya, dan satu-dua titik liar tidak menarik label.
3. Bila belum ada: raycast ke titik fitur sepanjang garis pandang, lalu *hit test* ARCore dari titik layar (memakai titik fitur internal ARCore; hanya bila HP belum bergeser > 4 cm atau 4° sejak frame diambil), lalu ke **bidang tegak** (mis. layar atau dinding tempat gambar padi). Bidang datar (tanah, meja) hanya dipakai bila HP menghadap ke bawah lebih dari ±45°.
4. Bila semuanya belum ada, Unity menunggu hingga 2,5 detik (titik fitur bertambah saat HP digerakkan pelan; setelah 0,6 detik muncul toast "Mengunci posisi label · geser HP pelan ke kiri-kanan"). Setelah itu baru dipakai perkiraan dari titik fitur di seluruh layar atau jarak label terakhir.
5. Label diikat ke `ARAnchor` dunia di titik tempat label muncul. Anchor tidak ditempel ke bidang, karena bidang ARCore terus diperbarui dan digabung sehingga anchor yang menempel padanya bisa melompat atau hilang.
6. **Label dikunci di bagian yang terdeteksi, jaraknya diperbaiki sampai pasti** (sejak 13 Des 2026). Label tetap di garis pandang dari kamera saat foto diambil; yang boleh berubah hanya jaraknya di garis itu, dan hanya oleh **bukti yang lebih kuat**. Bukti jarak: perkiraan 0, bidang 4, titik fitur 0,4 per titik (25 titik = 10), jarak dari gerak HP (lihat 6a) setengah paralaksnya dalam piksel. Label dengan bukti ≥ 10 dikunci; label yang belum pasti terus diperbaiki paling lama 25 detik (`refineMax`), juga setelah HP bergeser. Perbaikan digeser halus (±0,3 detik), sehingga label tampak meluncur ke tanaman, bukan melompat. Perbaikan pertama yang menggeser label > 2 cm memunculkan toast "Posisi label disesuaikan (gerak HP / titik fitur, ±… m)". Hasil scan baru yang digabung ke label lama juga memindahkan label bila jaraknya jauh lebih pasti (bukti > bukti label + 1).

   Sebelumnya label dikunci begitu HP bergeser 3 cm / berputar 4° atau 3 detik lewat. Di HP uji, ARCore hampir tidak memberi titik fitur (lihat tabel di bawah), jadi banyak label terkunci pada **perkiraan jarak**. Jarak yang salah tidak tampak selama HP diam, tetapi saat HP digeser label ikut bergeser terhadap tanaman (paralaks). Itulah sebab label **kadang tetap di tempat** (jarak dari titik fitur) **dan kadang tidak** (jarak hanya perkiraan).

6a. **Jarak dari gerak HP** ([`DepthFromMotion.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/DepthFromMotion.cs)). Cara ini tidak bergantung pada titik fitur ARCore. Tanaman pasti berada di garis pandang dari kamera saat foto diambil. Bagian kecil gambar di titik tanaman (13 × 13 sampel, ±12 piksel, dari bidang Y gambar CPU ARCore frame `seq` itu) dicari lagi pada gambar kamera setelah HP bergeser. Setiap kemungkinan jarak 0,12–3 m diproyeksikan ke gambar baru (garis epipolar, memakai pose ARCore dan intrinsik kamera), dan jarak yang bagian gambarnya paling mirip adalah jarak tanaman. Kemiripan diukur dengan korelasi silang ternormalisasi, sehingga tidak terpengaruh perubahan terang. Bentuk bagian gambar ikut diubah sesuai perpindahan kamera. Karena pose ARCore bisa sedikit meleset, dicari juga ±3 piksel di samping garis.
   - **Hasil ditolak** bila: HP bergeser < 8 mm tegak lurus garis pandang, kemiripan < 0,8, ada tempat lain di garis yang hampir sama miripnya (pola berulang), atau paralaks < 5 piksel. Permukaan polos tidak punya bagian gambar rujukan.
   - **Penggabungan.** Satu hasil berparalaks ≥ 14 piksel atau dua hasil yang sepakat (selisih ≤ 8 %) sudah memindahkan label. Label baru **dikunci** bila minimal tiga hasil sepakat dari pergeseran HP yang berbeda jauh (paralaks terbesar ≥ 1,4 × terkecil) dan paralaks terbesarnya ≥ 20 piksel (galat ±5 %). Syarat pergeseran berbeda ini penting: arah kamera ARCore yang meleset tetap menggeser hasil beberapa piksel di sepanjang garis, dan galat jaraknya mengecil saat paralaks membesar, sehingga hasil dari pergeseran kecil dan besar tidak sepakat.
   - **Pengambilan gambar** ([`FrameStreamer.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Scripts/FrameStreamer.cs)). Bidang Y 8 frame terakhir yang dikirim disimpan, dan bagian gambar rujukan diambil saat hasil `validated` tiba. Selama ada label yang belum pasti, gambar Y tetap diambil ±5 kali per detik walau analisis dijeda setelah hasil tervalidasi. Gambar hanya disalin, tanpa konversi (±0,3 MB). Paling banyak 2 label dicocokkan per gambar (±2–3 ms per label di Editor).
   - **Uji sintetis** ([`MotionDepthCheck.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Editor/MotionDepthCheck.cs), menu *AgroLens → Uji jarak dari gerak HP*). Gambar kamera buatan dirender dari foto padi aplikasi di "layar laptop" miring di depan dinding bertekstur. Hasil 13 Des 2026, semua lulus:
     - 6 kasus geser 1,5–4 cm, layar 30 cm–1,2 m, termasuk HP miring 8° dan derau + perubahan terang: galat jarak 0,0–0,3 %.
     - HP hanya diputar, HP maju 5 mm saja, permukaan polos, dan pola garis berulang: semua ditolak, tidak ada jarak yang salah.
     - Rangkaian geser pelan 4 mm per gambar: label dikunci setelah geser 20–24 mm, galat 0,1–0,2 %.
     - Pose ARCore tidak sempurna:
       - getar 1,5 mm / 0,25° tiap gambar: dikunci dengan galat 7 %;
       - arah meleset tetap 0,6°: semua ditolak, label tetap di perkiraan awal;
       - arah meleset 0,4° + getar, layar 1 m: label dipindah tetapi tidak dikunci.

     Label tidak pernah dikunci di jarak yang salah.

     Uji ini memakai pose yang diketahui. Ketelitian di HP bergantung pada pose ARCore, dan **belum diuji di HP**.

     ```powershell
     & "C:\Program Files\Unity\Hub\Editor\2022.3.62f3-x86_64\Editor\Unity.exe" -batchmode -projectPath "unity\Agrolens_AR_PTC" -executeMethod AgroLens.AR.EditorTools.MotionDepthCheck.RunFromCommandLine -logFile motion_check.log
     ```
7. Hasil baru yang jatuh di dekat label lama (≤ 25 cm, atau berimpit di layar pada kedalaman serupa) hanya memperbarui isi label itu, tidak membuat label kembar. Untuk hasil dengan kelas yang sama jangkauannya lebih lebar (40 % lebar layar): satu label per tanaman. **Bila label lama itu tampak lebih dari 12 % lebar layar dari bagian yang baru terdeteksi** (dilihat dari posisi kamera saat foto diambil), label dipindah ke bagian itu dengan anchor baru (toast "Label dipindah ke bagian yang terdeteksi"). Sebelum 11 Des 2026 label lama selalu dipertahankan di tempatnya, sehingga hasil scan yang benar tampil di titik yang salah.
8. Saat pelacakan ARCore hilang (status "Gerakkan HP perlahan"), label disembunyikan dan muncul lagi di tempatnya setelah pelacakan pulih.
9. **Kunci lokasi label** (`UpdateStability`). Label terikat ke anchor dunia, jadi posisinya di layar hanya benar selama pose kamera dan anchor dari ARCore benar. Uji di HP (11 Des 2026): saat pelacakan lemah, ARCore mengoreksi pose secara mendadak dan label tampak bergeser atau melayang cepat. Sekarang label disembunyikan sebentar, lalu muncul lagi di tempatnya setelah pose tenang, bila:
   - pose kamera melompat dalam satu frame (> 10 cm atau > 25°, atau > 2,5 m/s / 400°/s saat frame lambat): tidak mungkin dari gerakan tangan, jadi itu koreksi pelacakan (label disembunyikan 0,6 detik);
   - kecepatan kamera menurut ARCore > 1,2 m/s (label disembunyikan selama gerakan, ditambah 0,3 detik);
   - anchor label digeser ARCore > 3 cm dalam satu frame (label itu disembunyikan 0,5 detik);
   - status anchor bukan *Tracking*. Dulu label tetap tampil saat anchor *Limited*, padahal posenya tidak diperbarui.

   Diagnostik (status AR diketuk 5 kali) menampilkan baris `kunci lokasi: lompat kamera n · anchor n · terlalu cepat n · label dipindah n`. Angka lompatan yang terus naik saat HP dipegang diam berarti pelacakan ARCore di HP itu lemah (lihat tabel di bawah).

### Kenapa label kadang terlalu jauh atau terlalu dekat

| Penyebab | Yang terjadi | Penanganan |
|---|---|---|
| Titik fitur di kotak tanaman sedikit (permukaan polos/mengilap seperti layar laptop, cahaya kurang, HP diam) | Label ditempel dengan **perkiraan jarak** (toast: "perkiraan jarak · geser HP sedikit ke samping agar label pas"), memakai jarak label sebelumnya. Saat HP digeser, label perkiraan ikut bergeser terhadap tanaman | Titik dikumpulkan ±3 detik dan penempatan menunggu hingga 2,5 detik. Sejak 13 Des 2026 label perkiraan **tidak lagi dikunci**: geser HP 1–3 cm ke samping, lalu jaraknya diukur dari gerak HP (6a) dan label meluncur ke tanaman (toast "Posisi label disesuaikan (gerak HP …)"). |
| Garis pandang melewati sela daun dan mengenai **bidang tanah/meja** di belakang | Label menempel di tanah, lebih jauh dari daun | Bidang datar hanya dipakai bila HP menghadap ke bawah; diutamakan titik fitur di kotak tanaman. |
| Titik latar (dinding, keyboard, tanah) ikut masuk kotak | Kedalaman tertarik ke latar | Dipilih kelompok titik terdekat yang padat, bukan rata-rata semua titik. |
| Awal sesi AR, skala ARCore belum stabil | Jarak awal meleset beberapa cm | Anchor ARCore terus mengoreksi; jarak label yang belum pasti terus diperbaiki (paling lama 25 detik), lalu dikunci. |
| **ARCore tidak menghasilkan titik fitur maupun bidang yang sah** (uji di Infinix X6833B, layanan ARCore 1.57, dua kali: HP panas dan sedang dicas, lalu HP dingin dengan status suhu 0). Pada kedua uji: **semua** posisi titik fitur NaN (mis. 152/152), bidang 0, raycast garis pandang dan *hit test* ARCore native tidak mengenai apa pun (diagnostik `langkah kotak 0 · garis 0`), VIO hanya ±8,7 Hz (normal ±30 Hz) dengan ekstraksi fitur ±115 ms per frame. Pose awan titik sah dan *offset* trackable 0, jadi bukan kesalahan koordinat aplikasi. **Panas bukan penyebab utama** (NaN tetap terjadi saat HP dingin); panas hanya memperburuk (`RESOURCE_EXHAUSTED`, frame dilewati). Penyebab pastinya belum ditemukan. Dugaan: ekstraksi fitur ARCore terlalu lambat di HP ini saat Unity dan model berjalan bersamaan, atau beda versi klien ARCore (aplikasi 1.45, plugin Unity 1.42) | Tidak ada titik maupun bidang untuk mengukur kedalaman: kilau titik tidak tampak, dan label selalu jatuh ke perkiraan jarak (`instant`, ±0,5 m) yang bisa lebih dekat atau lebih jauh dari tanaman. Label pun bergeser saat HP digerakkan | Titik NaN dibuang di `UpdateCloud` (id lamanya dihapus), sehingga hanya titik sah yang dipakai bila ada. Sejak 13 Des 2026 jarak label diukur dari gerak HP (6a), yang hanya memakai gambar kamera dan pose ARCore, tidak memakai titik fitur. Langkah berikutnya: uji deteksi bidang di HP yang sama dengan aplikasi ARCore lain (mis. "Lihat di ruang Anda" pada hasil 3D Google Search). Bila di sana bidang juga tidak muncul, masalahnya di HP/ARCore; bila muncul, periksa beban CPU dan versi klien ARCore aplikasi. Untuk uji: tutup aplikasi lain dan pakai tanaman asli atau gambar cetak, bukan layar. |
| Model mendeteksi bercak di **sisi gambar kamera yang terpotong** di tepi layar (uji di HP: kotak "Blas" menempel di tepi kiri, label "diperbarui" tetapi tidak terlihat) | Label ditempel ke arah objek di luar layar | Deteksi yang pusatnya di luar layar diabaikan (lihat **Hanya yang tampak di layar**). |

**Diagnostik di HP:** ketuk status AR ("AR siap") 5 kali untuk menampilkan baris diagnostik di bawah strip sensor: status sesi AR, awan titik (`ARPointCloudManager` berjalan atau tidak), jumlah titik fitur frame ini, yang disimpan, dan yang tampak, jumlah bidang, serta cara label terakhir ditempel (`metode·jumlah titik·jarak`). Baris kedua juga menampilkan ukuran frame yang dikirim (`frame 480×640`) dan kecepatan gerak gambar (`gerak n°/s (p n · g n cm/s)`: total, putar dalam derajat/detik, geser dalam cm/detik). Baris ketiga: jumlah titik NaN per frame, satu contoh titik sah (koordinat sesi dan di depan kamera), dan langkah penempatan terakhir (`kotak n` titik di kotak tanaman, `garis n` hasil raycast garis pandang, `layar n`/`layar geser` hit test layar, `bidang`). Baris terakhir: `jarak dari gerak HP: cocok n · gagal n · terakhir … · jarak diperbaiki n · label <cara> bukti x [terkunci]`. `terakhir` berisi jarak·paralaks·kemiripan·geser bila cocok, atau alasan ditolak (mis. `geser 4 mm`, `tidak mirip 0.41`, `tidak unik`); `tanpa rujukan` berarti permukaan di titik tanaman polos. Ketuk 5 kali lagi untuk menyembunyikan. Dipakai karena log Unity tidak muncul di logcat pada build rilis.

Batasan yang tetap ada: gambar padi di layar laptop/HP adalah bidang datar mengilap, jadi label menempel di permukaan layar itu (bukan di "kedalaman" gambar). Pada tanaman sungguhan, daun bertekstur memberi banyak titik fitur. ARCore Depth API tidak dipakai karena menghitung peta kedalaman tiap frame (lebih berat dan tidak tersedia di semua HP).

## Orientasi gambar dan kecepatan frame

- **Gambar ke model harus tegak.** `FrameStreamer` mengambil gambar CPU ARCore dengan `XRCpuImage.Transformation.MirrorX` (urutan baris dibalik = baris bawah dulu, seperti tekstur Unity), lalu `Rotate` memutarnya searah jarum jam sesuai orientasi layar, dan `EncodeArrayToJPG` menyimpannya sebagai JPEG. Sebelum 10 Des 2026 dipakai `MirrorY`, yang membalik kiri-kanan tiap baris, bukan urutan baris. Akibatnya gambar yang dianalisis model **terbalik 180°**, dan kotak/label AR tertempel di titik cerminnya terhadap tengah gambar: bercak di kiri atas diberi label di kanan bawah. Hal ini terlihat di log uji (teks tab browser di frame terbaca terbalik) dan di screenshot (penanda Blas jatuh di bercak lain yang letaknya berseberangan). `CameraImageMap` sudah menganggap gambar tegak, jadi tidak perlu diubah.
- **Langganan `frame_result`.** `FrameStreamer.OnEnable` bisa berjalan sebelum `AgroBridge.Awake`, saat `AgroBridge.Instance` masih null, sehingga balasan Flutter tidak pernah didengar. Setiap frame lalu menunggu batas 2 detik: analisis hanya ±0,5 frame/detik padahal satu analisis ±0,4 detik. Langganan kini diulang di `Start` dan saat frame diambil sampai berhasil (`ListenForResults`).

## Hanya objek padi

Kotak YOLO baru dianggap objek padi bila sel berwarna tanaman (hijau sampai kuning-coklat) ada di sekitar kotak **dan** mengisi minimal 10 % isi kotak itu sendiri ([`lib/ml/rice_gate.dart`](../lib/ml/rice_gate.dart)). Aturan kedua menolak kotak di area gelap, bingkai layar, atau meja di sebelah tanaman. Aturan ini berlaku untuk semua frame dari Unity. HUD AR hanya menggambar kotak dengan keyakinan ≥ 45 % yang isinya minimal 25 % berwarna tanaman.

**CNN hanya melihat area tanaman.** Untuk frame RGB dari Unity, MobileNetV3 tidak lagi diberi seluruh frame. Yang diberikan adalah potongan di sekitar sel berwarna tanaman (`plantCropRect` di `rice_gate.dart`, `cropRgb` di `frame_preprocess.dart`, dipanggil dari `scan_worker.dart`):

- 2 % sel terluar di tiap sisi dibuang.
- Setiap sisi minimal 0,30 frame, dan rasionya dijaga 3:4 sampai 4:3.
- Bila tanaman kurang dari 4 % frame, atau potongannya ≥ 80 % frame, frame utuh yang dipakai.

Latar yang bukan tanaman (bingkai layar, keyboard, meja) sebelumnya menyeret CNN ke Hawar: 16 dari 40 frame uji HP salah dengan yakin. Dengan potongan, 31 dari 40 benar dan tidak ada yang salah dengan yakin. Sampel golden dan uji checksum tetap memakai frame utuh, dan YOLO tetap melihat frame utuh. Batas potongan ditulis di log uji (`potong x1,y1,x2,y2`).

## Agar HP tidak panas, macet, atau tertutup paksa

| Langkah | Letak |
|---|---|
| HP dengan RAM < 3 GB (atau low-RAM menurut Android) selalu memakai mode hemat (frame lebih jarang, 24 fps). | `ArBridge.kt` (`deviceState`), `unity_scan_page.dart` |
| Model memakai 1 thread CPU (paling banyak 2); inti lain untuk Unity dan ARCore. | `unity_scan_page.dart` |
| Titik pelacakan: satu mesh (≤ 90 titik, satu draw call, tanpa shader tambahan); kanvasnya mati saat analisis dijeda atau detail/panduan terbuka. Titik fitur disimpan paling banyak 900 dan dibuang setelah 3 detik. | `PointSparkles.cs`, `ScanController.cs` |
| Elemen HUD yang beranimasi tiap frame (bidik, panel analisis, tombol pindai, titik status, kotak deteksi, titik pelacakan) dan kartu hasil berada di kanvas anak masing-masing, sehingga kanvas utama tidak dibangun ulang tiap frame. Kanvas yang tidak tampak dimatikan dan animasinya dilewati. | `ScanHud.cs` |
| Gambar kamera tidak dikirim ke Flutter selama analisis dijeda (tombol tengah, atau otomatis setelah label ditempel), lembar detail atau panduan terbuka, atau halaman lain di atas Scan AR. | `ScanController.cs` (`UpdateStreaming`) |
| Frame dikirim dengan sisi terpanjang ≤ 640 px. Gambar CPU ARCore (640 × 480) dikirim utuh; Flutter memperkecilnya ke 416 px (YOLO) dan 224 px (CNN) dengan rata-rata kotak seperti dataset. Batas 416 px tidak dipakai karena faktor pengecilan bulat membuat gambar 640 × 480 menjadi 320 × 240, lalu diperbesar lagi oleh Flutter sehingga bercak kecil hilang. Scene memang sudah menyimpan 640 sejak awal. Frame baru hanya dikirim setelah frame sebelumnya selesai dianalisis, dan frame saat HP bergerak cepat atau gelap tidak dianalisis. | `FrameStreamer.cs`, `frame_quality.dart` |
| Tampilan dikunci 30 fps; render tanpa MSAA, HDR, bayangan, dan depth texture. | `ScanController.cs`, `AgroExport.cs` |
| Suhu HP dicek tiap 5 detik. Status *moderate* atau memori menipis → mode hemat (`eco`). Status *severe* (3) → analisis diperlambat, paling cepat tiap 1,5 detik. Status *critical* (4) ke atas → analisis dijeda sampai HP dingin. Status 3 tidak lagi menjeda karena Infinix X6833B sudah menyatakan status 3 saat CPU baru 55 °C (kulit ±47 °C), ±2 menit setelah Scan AR dibuka, sehingga analisis hampir selalu terjeda. | `unity_scan_page.dart`, `ArBridge.kt` (`deviceState`) |
| Unity dijeda saat Tanya AgroLens dibuka di atas Scan AR, dan saat halaman ditutup. | `unity_scan_page.dart` |

## Penyematan ke aplikasi Flutter

Paket yang dipakai adalah [`flutter_embed_unity`](https://pub.dev/packages/flutter_embed_unity) 2.0.0 beserta `flutter_embed_unity_2022_3_android` (implementasi Android untuk Unity 2022.3). `flutter_unity_widget` tidak dipakai karena versi stabil terakhirnya (2022.2.1, Januari 2024) belum mendukung Android Gradle Plugin 8 ke atas.

**Alur di aplikasi**
1. Tombol **Deteksi** (halaman Scan) memanggil `ArChannel.hasUnity()`. Bila tampilan Unity ikut di APK, yang dibuka [`UnityScanPage`](../lib/features/ar/unity_scan_page.dart); bila tidak, halaman Scan menampilkan pesan bahwa tampilan Scan AR belum ikut di aplikasi.
2. `UnityScanPage` memeriksa ARCore dan izin kamera, lalu menampilkan `EmbedUnity`. Bila izin kamera pernah ditolak dengan "Jangan tanya lagi", tombol **Buka Pengaturan** membuka info aplikasi di Pengaturan Android. Saat pengguna kembali dari Play Store (memasang ARCore) atau dari Pengaturan, halaman memeriksa ulang sendiri tanpa perlu menekan tombol lagi.
3. Pesan `frame` dari Unity didekode (JPEG → RGB) dan dianalisis `ScanSession` (YOLO26n + MobileNetV3 + Plant Health Model, CPU 1 thread), lalu dibalas `frame_result`.
4. Saat hasil stabil ±1,5 detik: diagnosis PHM v5 (hasil tanpa kotak YOLO, yaitu "tampak sehat" K4 dan "dugaan" dari klasifikasi seluruh gambar K5, ditempel di tengah layar) (`scanResultOf`, `describeHealth`, `phmCheckJson`), simpan ke Riwayat dengan tanda Scan AR (hasil yang sama tidak disimpan lagi dalam 60 detik, juga bila Scan AR ditutup lalu dibuka lagi), HP bergetar singkat, lalu kirim `validated` (termasuk `term` dan `risk` PHM v5) ke Unity untuk ditempel sebagai label dan ditampilkan di kartu hasil.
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

Tanpa folder ini aplikasi tetap bisa dibuild; tombol **Deteksi** hanya menampilkan pesan bahwa tampilan Scan AR belum ikut.

Build pertama setelah ekspor lama karena Gradle mengompilasi kode C++ IL2CPP Unity (di laptop 4 core sekitar 45 menit per arsitektur; build berikutnya memakai cache). Untuk uji di HP 64-bit cukup satu arsitektur:

```powershell
flutter build apk --debug --target-platform android-arm64
```

Tanpa `--target-platform`, armeabi-v7a dan arm64-v8a sama-sama dikompilasi.

Bila Gradle gagal dengan *Unable to establish loopback connection* (Java gagal membuat soket di folder TEMP Windows), pindahkan TEMP ke folder biasa untuk sesi PowerShell itu:

```powershell
New-Item -ItemType Directory -Force D:\tmp_gradle; $env:TEMP = "D:\tmp_gradle"; $env:TMP = "D:\tmp_gradle"
```

**Build uji dengan log scan (`AGRO_SCAN_LOG`)**

```powershell
flutter build apk --release --target-platform android-arm64 --dart-define=AGRO_SCAN_LOG=true
```

Pada build ini, setiap frame yang dianalisis Scan AR dicatat ke `Android/data/com.kelompok404.agrolens/files/agroscan/<waktu>/log.txt` (juga ke logcat dengan awalan `AgroScan`), bersama frame JPEG-nya (`f<seq>.jpg`). Isi tiap baris:

- waktu `pre+yolo+cnn` ms
- kotak YOLO dan hasil CNN dua teratas
- porsi tanaman, batas potongan CNN
- kasus PHM dan kemajuan validasi
- bagian gambar yang tampak di layar

Hasil tervalidasi ditulis sebagai baris `AgroScan VALID` dan **tidak disimpan ke Riwayat**. Ambil log dan frame-nya dengan:

```powershell
adb pull /storage/emulated/0/Android/data/com.kelompok404.agrolens/files/agroscan .
```

Build biasa (tanpa `--dart-define`) tidak menulis log apa pun.

**Penyesuaian yang dilakukan skrip ekspor** ([`AgroExport.cs`](../unity/Agrolens_AR_PTC/Assets/AgroLens/Editor/AgroExport.cs))
- Pengaturan Player disamakan dengan aplikasi: minSdk 26, IL2CPP, ARMv7 + ARM64, OpenGL ES 3, dan ARCore *Optional* (manifest `com.google.ar.core = optional`, sama dengan aplikasi).
- `unityLibrary/build.gradle` ditulis ulang untuk Android Gradle Plugin 9 dan Gradle 9 yang dipakai aplikasi. Ekspor asli Unity 2022.3 memakai `exec`, `lintOptions`, `aaptOptions`, dan `packagingOptions` yang sudah tidak tersedia.
- IL2CPP dikompilasi dengan NDK bawaan Unity (r23b), karena NDK aplikasi Flutter lebih baru.
- `arcore_client.aar` (ARCore 1.42) tidak dipakai. Aplikasi sudah memakai `com.google.ar:core:1.45.0` (cek ARCore di `ArBridge.kt`), sehingga kelas ARCore tidak dobel.
- Package manifest `unityandroidpermissions.aar` diganti dari `com.google.ar.core` menjadi `com.unity3d.plugin.permissions`, karena namespace yang sama dengan library ARCore membuat penggabungan manifest gagal.
- Unity tidak memaksa layar penuh.

**Sisi Android aplikasi**
- `android/settings.gradle.kts` dan `android/app/build.gradle.kts` memasukkan `:unityLibrary` hanya bila foldernya ada; `android/build.gradle.kts` menambah repositori `flatDir` ke `unityLibrary/libs`.
- `MainActivity` turunan `FakeUnityPlayerActivity` (dibutuhkan Unity saat memakai ARCore). `android:configChanges` di manifest sudah lengkap.

**Catatan**
- Hanya satu `EmbedUnity` yang dapat tampil sekaligus. Unity tetap berada di memori (dijeda) setelah halaman ditutup.
- Unity tidak berjalan di emulator; uji di HP Android asli dengan ARCore.
