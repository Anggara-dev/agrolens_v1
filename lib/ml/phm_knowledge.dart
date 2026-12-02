// Basis pengetahuan Plant Health Model (PHM) AgroLens — Dart murni.
//
// Berisi ciri penyakit padi yang didukung sistem dan arti tiap parameter sensor IoT. Semua isi diambil
// dari "PHM_v5_matriks_relasi.md" bagian 5, 7, dan 9 (sumber [S1]–[S22]). Tidak ada ciri, ambang, atau
// hubungan baru di file ini: file ini hanya menyusun pengetahuan itu agar dapat ditampilkan dan dipakai
// PHM untuk mencocokkan temuan kamera (SC) dengan karakteristik penyakit.
//
// Catatan rancangan: SC (YOLO + CNN) hanya mengenali KELAS gejala. Bentuk, warna, dan letak gejala
// yang lebih rinci tidak diukur model, sehingga PHM menampilkannya sebagai "ciri yang perlu dipastikan"
// oleh petani, bukan sebagai bukti yang sudah terbukti.
import '../l10n.dart';

/// Cara SC menandai gejala tiap kelas (dari cara anotasi dataset YOLO v3):
/// - per_bercak : setiap bercak diberi kotak sendiri (Blas, Bercak Cokelat)
/// - per_area   : area daun/rumpun yang bergejala diberi satu kotak (HDB, Tungro)
const Map<String, String> kScPattern = {
  'Blast': 'per_bercak',
  'Brown Spot': 'per_bercak',
  'Blight': 'per_area',
  'Tungro': 'per_area',
};

class DiseaseKnowledge {
  final String label; // kelas YOLO
  final String name; // nama untuk pengguna
  final String pathogen; // nama ilmiah penyebab
  final String agent; // jamur | bakteri | virus (teks pengguna)
  final List<String> signs; // ciri visual khas yang perlu dipastikan di lahan
  final List<String> lookAlike; // kondisi lain yang mirip dan cara membedakannya
  final String spread; // cara penyakit berkembang/menyebar (ringkas)
  final List<String> sources; // kode sumber [Sx]
  const DiseaseKnowledge({
    required this.label,
    required this.name,
    required this.pathogen,
    required this.agent,
    required this.signs,
    required this.lookAlike,
    required this.spread,
    required this.sources,
  });
}

/// Pengetahuan penyakit untuk [label] (kelas YOLO), atau null bila kelas tidak didukung.
/// Dibangun saat dipanggil agar teks mengikuti bahasa aktif.
DiseaseKnowledge? diseaseKnowledge(String? label) => switch (label) {
      'Blast' => DiseaseKnowledge(
          label: 'Blast',
          name: tr('Blas', 'Blast'),
          pathogen: 'Pyricularia oryzae',
          agent: tr('jamur', 'fungus'),
          signs: [
            tr('Bercak berbentuk belah ketupat (meruncing di kedua ujung), bagian tengah abu-abu keputihan, tepi cokelat.',
                'Diamond-shaped spots (pointed at both ends) with a grayish-white center and brown margin.'),
            tr('Pada fase bunting hingga keluar malai, leher malai dapat menghitam dan patah.',
                'From booting to heading, the panicle neck can turn black and break.'),
          ],
          lookAlike: [
            tr('Bercak cokelat: bercak lebih bulat atau oval, berwarna cokelat, tidak meruncing.',
                'Brown spot: rounder or oval brown spots that are not pointed.'),
          ],
          spread: tr('Spora menyebar lewat udara; infeksi membutuhkan daun basah selama beberapa jam.',
              'Spores spread through the air; infection needs leaves to stay wet for several hours.'),
          sources: const ['S1', 'S3', 'S4', 'S5'],
        ),
      'Blight' => DiseaseKnowledge(
          label: 'Blight',
          name: tr('Hawar Daun Bakteri', 'Bacterial Leaf Blight'),
          pathogen: 'Xanthomonas oryzae pv. oryzae',
          agent: tr('bakteri', 'bacteria'),
          signs: [
            tr('Garis kebasahan pada tepi daun mulai dari ujung, berubah kuning hingga keabu-abuan dan memanjang.',
                'Water-soaked streaks along the leaf edge starting at the tip, turning yellow to grayish and lengthening.'),
            tr('Pagi hari dapat terlihat tetesan cairan bakteri kekuningan pada daun.',
                'In the morning, yellowish bacterial droplets may be visible on the leaves.'),
          ],
          lookAlike: const [],
          spread: tr('Bakteri menyebar lewat air (genangan, banjir, percikan hujan) dan luka pada tanaman.',
              'The bacteria spread through water (standing water, floods, rain splash) and plant wounds.'),
          sources: const ['S3', 'S7', 'S8', 'S10', 'S20'],
        ),
      'Brown Spot' => DiseaseKnowledge(
          label: 'Brown Spot',
          name: tr('Bercak Cokelat', 'Brown Spot'),
          pathogen: 'Bipolaris oryzae',
          agent: tr('jamur', 'fungus'),
          signs: [
            tr('Bercak oval hingga bulat berwarna cokelat, sering dengan pusat abu-abu.',
                'Oval to round brown spots, often with a gray center.'),
            tr('Pada fase pemasakan, bercak gelap dapat muncul pada gabah.',
                'During ripening, dark spots can appear on the grains.'),
          ],
          lookAlike: [
            tr('Keracunan besi: bintik cokelat kecil mulai dari ujung daun bawah, daun kecokelatan merata, akar berlapis oranye-cokelat, pada tanah masam yang tergenang.',
                'Iron toxicity: small brown specks starting at the tips of lower leaves, evenly bronzed leaves, orange-brown coated roots, on flooded acidic soil.'),
          ],
          spread: tr('Berkembang saat udara lembap dan daun basah lama; lebih parah pada tanaman kekurangan air atau hara.',
              'Develops when air is humid and leaves stay wet; worse on plants short of water or nutrients.'),
          sources: const ['S9', 'S11', 'S12', 'S13', 'S14', 'S17', 'S22'],
        ),
      'Tungro' => DiseaseKnowledge(
          label: 'Tungro',
          name: 'Tungro',
          pathogen: 'RTBV + RTSV',
          agent: tr('virus, ditularkan wereng hijau', 'virus, spread by green leafhoppers'),
          signs: [
            tr('Daun menguning hingga oranye mulai dari ujung daun.', 'Leaves turn yellow to orange starting from the tip.'),
            tr('Tanaman kerdil dan jumlah anakan berkurang.', 'Plants are stunted with fewer tillers.'),
          ],
          lookAlike: const [],
          spread: tr('Ditularkan wereng hijau dari tanaman sakit; tidak ditentukan oleh suhu, kelembapan, atau tanah.',
              'Spread by green leafhoppers from infected plants; not determined by temperature, humidity, or soil.'),
          sources: const ['S2', 'S3', 'S18', 'S19'],
        ),
      _ => null,
    };

/// Arti tiap parameter sensor dan cara PHM memakainya (untuk penjelasan ke pengguna).
String phmSensorMeaning(String key) => switch (key) {
      'temp' => tr('Suhu udara (DHT22). Dinilai bersama kelembapan udara menurut rentang tiap penyakit.',
          'Air temperature (DHT22). Assessed together with air humidity against each disease\'s range.'),
      'hum' => tr('Kelembapan udara (DHT22). Yang dinilai adalah lamanya udara sangat lembap dalam 24 jam, karena infeksi butuh daun basah berjam-jam.',
          'Air humidity (DHT22). What matters is how long the air stays very humid within 24 hours, since infection needs hours of leaf wetness.'),
      'soil' => tr('Kelembapan tanah (probe). Menunjukkan tanah kering atau jenuh, bukan ketinggian air.',
          'Soil moisture (probe). Shows whether the soil is dry or saturated, not the water depth.'),
      'ph' => tr('pH tanah. Padi umumnya tumbuh baik pada pH 5,5–7,0.', 'Soil pH. Rice generally grows well at pH 5.5–7.0.'),
      _ => '',
    };
