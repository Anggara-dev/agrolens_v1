# NLP Ask AgroLens — rancangan, implementasi, dan pengujian

Dokumen ini menjelaskan logika *Natural Language Processing* (NLP) yang menggantikan `MockChatService`
(pencocokan kata kunci + jeda palsu 900 ms) pada fitur **Ask AgroLens** (SRS FR-29 s.d. FR-32).

## 1. Analisis kebutuhan

| Sumber | Kebutuhan | Implikasi NLP |
|---|---|---|
| FR-29 | AI Assistant dapat diakses dalam pengalaman Scan/AR | Dipanggil dari `ChatPage` (layar Scan, Utama, Notifikasi) — tanpa mengubah UI |
| FR-30 | Pengguna bertanya tentang hasil pemeriksaan & kondisi tanaman | Klasifikasi **maksud (intent)** dari kalimat bebas bahasa Indonesia, termasuk bahasa tidak baku & salah ketik |
| FR-31 | Respons berkaitan dengan hasil analisis & data lingkungan yang tersedia | Jawaban **diisi dari data nyata**: hasil scan/Riwayat, sensor IoT (Firebase), umur tanam |
| FR-32 | Informasi/rekomendasi relevan dengan konteks pemeriksaan | Ekstraksi **entitas** (penyakit, parameter sensor, aspek) + **konteks percakapan** ("cara mengatasinya?") |
| NFR-05 | Bahasa Indonesia yang mudah dipahami | Korpus, normalisasi, dan jawaban berbahasa Indonesia |
| NFR-08 | Informasi jelas saat data tidak tersedia | Jawaban berbeda bila belum ada scan / sensor mati / data kedaluwarsa |
| NFR-20 | Hasil = informasi pendukung | Kalimat penafian pada jawaban penilaian/penanganan |

## 2. Bagian proyek yang diintegrasikan

| File | Peran | Perubahan |
|---|---|---|
| `lib/screens/chat.dart` | UI chat (tidak diubah tampilannya) | 1 baris: mengirim `history: t.msgs` agar NLP tahu konteks |
| `lib/data.dart` | Interface `ChatService` | Parameter opsional `history`; `chatService` jadi variabel yang bisa diganti; `MockChatService` dibiarkan (tidak dipakai) |
| `lib/main.dart` | Inisialisasi layanan | 1 import + `chatService = NlpChatService();` (pola sama seperti `sensorService`) |
| `pubspec.yaml` | Aset | `- assets/nlp/` |
| `lib/state.dart`, `lib/cloud.dart` | Data Riwayat, sensor, thread chat | **Tidak diubah** — hanya dibaca |

## 3. Metode & teknologi

**Pilihan: NLP on-device (Dart murni) — tanpa dependensi baru, tanpa server, berjalan offline.**

Alasan dibanding API LLM (Gemini/OpenAI):
- Proyek hanya memakai Firebase Auth + Realtime Database (tanpa Cloud Functions), sehingga kunci API tidak bisa disimpan aman di server.
- Sawah sering minim sinyal; NLP lokal tetap berjalan (sejalan dengan cache offline Firebase).
- Hasil **deterministik dan dapat diuji** (`flutter test`), jawaban tidak mengarang angka karena hanya mengisi fakta yang ada.

| Tahap | Metode |
|---|---|
| Case folding & pembersihan | huruf kecil, huruf berulang dirapikan (`halooo` → `halo`) |
| Tokenisasi | regex `[a-z]+` dan angka (`6,5`) |
| Normalisasi | kamus kata tidak baku → baku (`gmn` → `bagaimana`, `kelembaban` → `kelembapan`, `hdb` → `hawar daun bakteri`) |
| Koreksi ejaan | jarak *Optimal String Alignment* (Damerau-Levenshtein) ke kosakata korpus; kata ≥ 6 huruf, huruf awal sama |
| Stopword | daftar stopword bahasa Indonesia (kata tanya dipertahankan karena informatif) |
| Stemming | stemmer berbasis kamus kata dasar (penyederhanaan Nazief–Adriani) + imbuhan lisan (`ng-`, `ny-`, `-in`) |
| Ekstraksi entitas | *gazetteer* (frasa terpanjang lebih dulu): penyakit, parameter sensor, aspek (gejala/penyebab/penyebaran), angka |
| Representasi fitur | unigram + bigram kata dasar; entitas penyakit/parameter diganti penanda (`ent_penyakit`) — *delexicalization* |
| Klasifikasi intent | **Multinomial Naive Bayes** + Lidstone smoothing (α = 0,1), dilatih saat aplikasi dibuka dari korpus 428 kalimat / 14 intent |
| Deteksi di luar topik | ditolak bila keyakinan < 0,45 atau cakupan kosakata domain < 50% |
| Manajemen dialog | pertanyaan lanjutan pendek (`kalau tungro?`) memakai intent sebelumnya; rujukan `-nya` memakai penyakit dari percakapan, lalu dari hasil scan |
| Pembangkitan jawaban | templat per intent yang diisi fakta: skor & label scan, nilai sensor vs batas ideal (`sensorSpecs`), faktor lingkungan pendukung penyakit, riwayat & tren skor |

Intent: `sapaan`, `terima_kasih`, `bantuan`, `kondisi_tanaman`, `info_penyakit`, `penanganan`, `pencegahan`,
`lingkungan`, `pengairan`, `panen`, `keyakinan`, `riwayat`, `risiko`, `pemupukan`.

## 4. Alur kerja

```
Pertanyaan pengguna (ChatPage)
   │  + pertanyaan sebelumnya di thread
   ▼
[1] Preprocessing ─ case folding → tokenisasi → normalisasi → koreksi ejaan → stemming → stopword
   ▼
[2] Ekstraksi entitas ─ penyakit · parameter sensor · aspek · angka
   ▼
[3] Klasifikasi intent ─ Naive Bayes (fitur unigram+bigram, entitas disamarkan) → peluang per intent
   ▼
[4] Keputusan & konteks ─ tolak bila di luar topik · pertanyaan lanjutan · resolusi "-nya"
   ▼
[5] Konteks data nyata (NlpChatService.buildContext)
      hasil scan yang dibuka / pemeriksaan terakhir (app.records)
      sensor aktif (sensorNotifier, sensorTime, app.availableSensors, app.sensorFresh)
      riwayat (app.records) · umur tanam (app.daysSincePlanting) · satuan suhu (app.metric)
   ▼
[6] Pembangkitan jawaban (NlpResponder) + basis pengetahuan penyakit (assets/nlp/nlp_knowledge.json)
   ▼
Jawaban → ChatThread → app.saveThread → SharedPreferences + Firebase users/{uid}/threads
```

## 5. Komunikasi dengan backend & database

- **Membaca** (tanpa query baru): data sensor dari Realtime Database `devices/agrolens-01/...` yang sudah dialirkan
  `FirebaseSensorService` ke `sensorNotifier`/`sensorTime`; Riwayat `users/{uid}/records` yang sudah dimuat ke `app.records`.
- **Menulis**: tidak ada skema baru. Pertanyaan & jawaban tetap disimpan oleh mekanisme yang sudah ada
  (`ChatThread` → `app.saveThread` → `users/{uid}/threads`), sehingga `database.rules.json` tidak perlu diubah.
- Model NLP dilatih di perangkat dari aset JSON (± puluhan milidetik); tidak ada model yang diunduh dari server.

## 6. File yang ditambahkan

| File | Fungsi |
|---|---|
| `lib/nlp/nlp_text.dart` | Tokenisasi, normalisasi, koreksi ejaan (OSA), stemmer bahasa Indonesia |
| `lib/nlp/nlp_classifier.dart` | Multinomial Naive Bayes (latih & prediksi) |
| `lib/nlp/nlp_engine.dart` | NLU: entitas, fitur, keputusan intent, konteks dialog (`analyze`) |
| `lib/nlp/nlp_context.dart` | Struktur fakta (scan, sensor, riwayat) untuk jawaban |
| `lib/nlp/nlp_response.dart` | NLG: jawaban per intent dari fakta + basis pengetahuan |
| `lib/nlp/nlp_chat_service.dart` | `NlpChatService implements ChatService`: memuat aset, membangun konteks dari state aplikasi |
| `assets/nlp/nlp_corpus.json` | Data latih intent (bukan jawaban) + contoh pertanyaan |
| `assets/nlp/nlp_lexicon.json` | Normalisasi, stopword, kata dasar, gazetteer entitas |
| `assets/nlp/nlp_knowledge.json` | Pengetahuan 4 penyakit (gejala, kondisi, penyebaran, pengendalian, pencegahan, faktor sensor) |
| `test/nlp/nlp_test.dart`, `test/vectors/nlp_vectors.json` | Pengujian otomatis |
| `tools/nlp/*.py` | Referensi Python, pembuat aset, evaluasi, pembuat vektor uji |

**Dependensi tambahan: tidak ada.** Hanya memakai `dart:convert`, `dart:math`, dan `rootBundle` Flutter.

## 7. Pengujian

```powershell
flutter test test/nlp            # uji NLP saja
flutter test                     # semua uji (ML + NLP)
```

`test/nlp/nlp_test.dart` memeriksa:
1. stemmer, preprocessing, entitas, fitur, dan cakupan sama persis dengan referensi Python;
2. intent + keyakinan (selisih ≤ 1e-9) untuk 115 kalimat;
3. **akurasi dihitung di Dart**: held-out ≥ 95% dan pertanyaan di luar topik ditolak ≥ 90%;
4. 67 giliran dari 5 skenario percakapan (Blas lengkap, sehat + °F, tanpa data, data dari Riwayat, mode simulasi): intent, konteks, dan **teks jawaban persis**;
5. jawaban berubah bila data sensor berubah (bukan teks statis);
6. `NlpChatService` memuat aset lewat `rootBundle` dan tidak memakai nilai bawaan `app.lastResult` saat belum ada scan.

Hasil evaluasi referensi (`python tools/nlp/evaluate.py`, juga di `tools/nlp/hasil_evaluasi.json`):

| Uji | Hasil |
|---|---|
| 5-fold stratified cross-validation (428 kalimat) | **75,5%** (termasuk penolakan di bawah ambang) |
| Held-out 85 kalimat (bahasa gaul, salah ketik) | 98,8%, macro-F1 0,99 * |
| Pertanyaan di luar topik (15 kalimat) | 100% ditolak |

\* Set held-out ikut dipakai saat pengembangan (penyetelan ambang & penambahan korpus), sehingga angkanya optimistis;
angka cross-validation lebih objektif. Akurasi meningkat dengan menambah contoh pertanyaan nyata pengguna.

Di Logcat, tiap pertanyaan tercatat: `AgroLens NLP: intent=… (model|konteks, 97%) entitas=… token=…`.

## 8. Menambah/memperbaiki pengetahuan

1. Ubah `tools/nlp/build_assets.py` (korpus, normalisasi, pengetahuan), lalu `python tools/nlp/build_assets.py`.
2. `python tools/nlp/evaluate.py` — periksa akurasi.
3. Bila logika diubah, ubah **kedua** versi (`tools/nlp/nlp_reference.py` dan `lib/nlp/*.dart`), lalu
   `python tools/nlp/make_nlp_vectors.py` dan `flutter test test/nlp`.

## 9. Batasan

- Hanya memahami topik AgroLens (14 intent); di luar itu menjawab "belum memahami" beserta saran pertanyaan.
- Tingkat keyakinan (tinggi/sedang/rendah) tidak tersimpan di Riwayat; bila chat dibuka dari Utama, jawaban menyebutkan hal ini.
- Ambang faktor lingkungan per penyakit berasal dari literatur (PhilRice; Pacific Pests/IRRI) dan merupakan indikasi awal.
- Model AgroLens mendeteksi gejala penyakit, bukan serangga hama; pertanyaan "hama" dijawab dengan penjelasan ini.

Sumber pengetahuan: PhilRice, *Major diseases of the rice plant in the Philippines*; Pacific Pests, Pathogens, Weeds &
Pesticides — Rice blast (252), Rice bacterial leaf blight (418), Rice brown leaf spot (427).
