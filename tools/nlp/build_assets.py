# Membangun assets/nlp/*.json untuk Ask AgroLens (NLP on-device).
# Jalankan dari mana saja: python tools/nlp/build_assets.py
# Isi korpus = DATA LATIH intent (bukan jawaban). Jawaban dibangkitkan dari data scan/sensor/riwayat.
import json, sys
from pathlib import Path

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / 'assets' / 'nlp'
OUT.mkdir(parents=True, exist_ok=True)

# ----------------------------------------------------------------------------- leksikon
normalisasi = {
    # negasi & kata tanya tidak baku
    'gk': 'tidak', 'ga': 'tidak', 'gak': 'tidak', 'nggak': 'tidak', 'ngga': 'tidak', 'enggak': 'tidak', 'engga': 'tidak',
    'tdk': 'tidak', 'tak': 'tidak', 'kagak': 'tidak',
    'blm': 'belum', 'blum': 'belum',
    'sdh': 'sudah', 'udah': 'sudah', 'udh': 'sudah', 'dah': 'sudah', 'sudh': 'sudah',
    'brp': 'berapa', 'brapa': 'berapa', 'berapakah': 'berapa',
    'kpn': 'kapan', 'kapankah': 'kapan',
    'gmn': 'bagaimana', 'gimana': 'bagaimana', 'bgmn': 'bagaimana', 'gmana': 'bagaimana', 'bagaimanakah': 'bagaimana', 'gimna': 'bagaimana',
    'knp': 'kenapa', 'napa': 'kenapa', 'mengapa': 'kenapa', 'kenapakah': 'kenapa',
    'apaan': 'apa',
    # kata sambung & ganti
    'yg': 'yang', 'dgn': 'dengan', 'dg': 'dengan', 'utk': 'untuk', 'untk': 'untuk', 'aja': 'saja', 'aj': 'saja',
    'kalo': 'kalau', 'klo': 'kalau', 'kl': 'kalau', 'trus': 'terus', 'trs': 'terus', 'jg': 'juga', 'jga': 'juga',
    'bs': 'bisa', 'bsa': 'bisa', 'hrs': 'harus', 'pake': 'pakai', 'skrg': 'sekarang', 'skrng': 'sekarang', 'skg': 'sekarang',
    'tgl': 'tanggal', 'hr': 'hari', 'mgg': 'minggu', 'bln': 'bulan', 'thn': 'tahun', 'lg': 'lagi', 'dr': 'dari',
    'sy': 'saya', 'aq': 'saya', 'gw': 'saya', 'gue': 'saya', 'aku': 'saya', 'ku': 'saya',
    'km': 'kamu', 'lu': 'kamu', 'lo': 'kamu', 'kmu': 'kamu',
    'tq': 'terima kasih', 'thx': 'terima kasih', 'thanks': 'terima kasih', 'makasih': 'terima kasih', 'makasi': 'terima kasih',
    'mksh': 'terima kasih', 'trims': 'terima kasih', 'trimakasih': 'terima kasih', 'terimakasih': 'terima kasih',
    'ok': 'oke', 'okay': 'oke', 'okey': 'oke', 'okee': 'oke', 'hallo': 'halo', 'hello': 'halo', 'hi': 'hai', 'hay': 'hai',
    'info': 'informasi', 'infonya': 'informasinya',
    # ejaan baku
    'lembab': 'lembap', 'kelembaban': 'kelembapan', 'kelembabannya': 'kelembapannya', 'coklat': 'cokelat',
    'temperatur': 'suhu', 'temperature': 'suhu', 'temp': 'suhu',
    'blast': 'blas', 'blb': 'hawar daun bakteri', 'hdb': 'hawar daun bakteri', 'brownspot': 'bercak cokelat',
    'hst': 'hari setelah tanam', 'scanning': 'scan', 'skan': 'scan', 'discan': 'scan',
    # bentuk lisan
    'ngatasi': 'mengatasi', 'ngatasin': 'mengatasi', 'obatin': 'obati', 'nyemprot': 'semprot', 'nyiram': 'siram',
    'nyegah': 'mencegah', 'ncegah': 'mencegah', 'nanem': 'tanam', 'pupukin': 'pupuk', 'ngecek': 'cek', 'ngeliat': 'lihat',
    'liat': 'lihat', 'gede': 'besar', 'nular': 'menular', 'nyebar': 'menyebar', 'ngaruh': 'pengaruh', 'nanya': 'tanya',
    'ngobatin': 'mengobati', 'dikeringin': 'dikeringkan', 'diairin': 'diairi', 'ngapain': 'melakukan apa', 'biar': 'agar',
    'bgt': 'sangat', 'banget': 'sangat', 'gpp': 'tidak apa', 'emg': 'memang', 'emang': 'memang', 'bener': 'benar', 'ampuh': 'efektif',
}

stopwords = sorted(set('''
yang dan di ke dari ini itu untuk dengan pada adalah ialah saya kamu anda kita kami dia mereka sih dong deh ya yah nih
tuh kok lah kah pun juga saja tolong mohon min kak pak bu bang mas mbak agrolens atau tapi namun karena jadi lalu terus
kalau kemudian akan sedang ada apakah sebuah para oleh bagi seperti mau ingin pengen tanya nya the
'''.split()))

# Kata dasar (kamus stemmer). Ditambah otomatis dengan kata pada gazetteer entitas.
kata_dasar = sorted(set('''
air padi panen tanam rawat cegah atas obat semprot pupuk sakit penyakit hama daun gejala sebab tular sebar kuning
kering basah lembap ukur deteksi scan periksa kondisi sehat hasil yakin akurat benar salah suhu tanah udara asam basa
kapur genang alir kendali bantu tanya tahu jelas arti maksud saran lihat tampil catat simpan riwayat ulang banding naik
turun ubah tingkat nilai angka sensor alat mati hidup nyala potong buang musnah cabut bakar bajak bersih gulma benih
bibit varietas tahan jarak rapat tumbuh buah bulir gabah matang masak isi malai rumpun batang akar leher patah busuk
bercak hawar blas tungro wereng hijau cokelat bakteri jamur virus serang rugi bahaya parah rawan waspada potensi peluang
ancam guna pakai fungsi fitur cara langkah tindak solusi saran rekomendasi dosis urea kalium fosfor nitrogen silika
organik kimia subur hara nutrisi siram irigasi drainase cm genangan kering retak lama hari minggu bulan umur fase
vegetatif generatif estimasi kira perkira waktu jadwal kapan siap tua muda model ai cnn yolo kerja tentu putus sepakat
ragu percaya pasti meragukan beda kambuh muncul kembali bera serempak hindar jaga dukung picu memicu sembuh selamat
basmi tangan tangani kebun sawah lahan petak lingkung cuaca panas dingin data terbaru ideal normal batas cek terhubung
monitoring iot kurang lebih banyak sedikit tinggi rendah cukup tambah keluar masuk persen skor status ringkas kembang
baik buruk perkembangan halo hai pagi siang sore malam selamat kabar salam permisi terima kasih oke paham mengerti siap
mantap bantu panduan contoh bingung mulai pertanyaan jawab asisten bot help menu aplikasi kenal fungsi pertama terakhir
sering kali histori tren mingguan persiapan preventif rotasi gilir perlakuan rendam pengapuran dolomit npk tambahan susul
kesuburan unsur efektif berimbang kena terindikasi tumbuhan tanaman diagnosis informasi keadaan
berapa bagaimana kapan kenapa apa siapa mana sekarang tidak belum sudah perlu harus bisa
setelah laku ambil butuh henti tunjuk runduk atur cerita mungkin pengaruh selang risiko cocok tepat gagal jenis musim
petani datang depan aju akurasi fungisida pestisida bakterisida agar supaya tentang tetap paling masih lain luar
'''.split()))

# Gazetteer entitas: kanonik -> sinonim (frasa ditulis apa adanya; dinormalisasi oleh preprocessor)
entitas = {
    'penyakit': {
        'Blast': ['blas', 'penyakit blas', 'busuk leher', 'patah leher', 'potong leher', 'blas daun', 'blas leher'],
        'Blight': ['hawar daun bakteri', 'hawar daun', 'hawar', 'kresek', 'blight', 'bacterial leaf blight'],
        'Brown Spot': ['bercak cokelat', 'bercak daun cokelat', 'brown spot', 'bintik cokelat'],
        'Tungro': ['tungro', 'virus tungro'],
    },
    'parameter': {
        'temp': ['suhu', 'suhu udara', 'panas', 'dingin'],
        'hum': ['kelembapan udara', 'lembap udara', 'humidity', 'rh'],
        'soil': ['kelembapan tanah', 'lembap tanah', 'kadar air tanah', 'air tanah', 'tanah kering', 'tanah basah'],
        'ph': ['ph', 'ph tanah', 'keasaman', 'keasaman tanah', 'asam', 'basa'],
        'lembap': ['kelembapan', 'lembap'],  # ambigu -> tanah & udara
    },
    'aspek': {
        'gejala': ['gejala', 'ciri', 'ciri ciri', 'tanda', 'tanda tanda', 'seperti apa'],
        'penyebab': ['penyebab', 'sebab', 'disebabkan', 'memicu', 'pemicu', 'kenapa bisa', 'karena apa'],
        'penyebaran': ['menular', 'penularan', 'menyebar', 'penyebaran', 'tular', 'sebar'],
    },
}

kata_lanjutan = ['kalau', 'terus', 'lalu', 'bagaimana dengan', 'gimana dengan', 'yang']

# Kata umum: tidak dihitung saat menilai apakah pertanyaan masih dalam topik (cakupan kosakata).
kata_umum = sorted(set('apa berapa bagaimana kapan kenapa siapa mana sekarang tidak belum sudah bisa harus perlu cara saja lagi sangat memang melakukan laku'.split()))

# ----------------------------------------------------------------------------- korpus intent (DATA LATIH)
korpus = {
    'sapaan': [
        'halo', 'hai', 'hai agrolens', 'halo min', 'selamat pagi', 'selamat siang', 'selamat sore', 'selamat malam',
        'assalamualaikum', 'permisi', 'hallo', 'hi', 'pagi', 'halo selamat pagi agrolens', 'hai apa kabar', 'apa kabar',
        'halo kak', 'salam', 'hai bot', 'halo saya petani baru', 'selamat pagi min', 'halo apa kabar hari ini',
        'halo agrolens', 'hai selamat malam', 'permisi mau tanya', 'salam kenal',
    ],
    'terima_kasih': [
        'terima kasih', 'makasih ya', 'terima kasih banyak', 'thanks', 'oke terima kasih infonya', 'sip makasih',
        'oke paham', 'baik saya mengerti', 'mantap terima kasih', 'siap terima kasih', 'oke siap', 'terima kasih penjelasannya',
        'jelas sekali terima kasih', 'ok', 'baik terima kasih', 'sudah cukup terima kasih', 'oke mengerti', 'wah membantu sekali',
        'sip', 'mantap', 'paham sekarang',
        'oke makasih banyak', 'siap mengerti', 'baik paham', 'terima kasih atas bantuannya',
    ],
    'bantuan': [
        'apa yang bisa kamu lakukan', 'kamu bisa bantu apa saja', 'fitur ini untuk apa', 'bagaimana cara menggunakan agrolens',
        'saya harus tanya apa', 'kamu siapa', 'apa itu ask agrolens', 'bantuan', 'tolong bantu saya', 'cara pakai fitur chat ini',
        'pertanyaan apa yang bisa saya ajukan', 'kamu bisa jawab apa', 'menu bantuan', 'bagaimana cara scan padi',
        'cara memakai aplikasi ini', 'apa fungsi asisten ini', 'contoh pertanyaan', 'saya bingung harus mulai dari mana',
        'help', 'panduan penggunaan', 'kamu bisa apa', 'apa saja yang bisa ditanyakan',
        'fitur apa saja yang ada', 'apa kegunaan kamu', 'kamu asisten apa', 'bagaimana cara bertanya', 'apa yang bisa saya tanyakan ke kamu',
    ],
    'kondisi_tanaman': [
        'bagaimana kondisi padi saya', 'bagaimana kondisi padi ini', 'hasil scan nya apa', 'apa hasil pemeriksaan tadi',
        'padi saya sehat tidak', 'apakah tanaman saya sehat', 'tanaman saya kenapa', 'padi ini kenapa', 'ada apa dengan padi saya',
        'jelaskan hasil scan ini', 'apa arti hasil scan', 'status kesehatan padi bagaimana', 'skor kesehatan padi berapa',
        'berapa persen kesehatan padi saya', 'apakah padi saya terkena penyakit', 'padi saya sakit apa', 'daun padi saya kenapa',
        'kondisi tanaman sekarang', 'hasil deteksinya apa', 'apa yang terdeteksi', 'penyakit apa yang terdeteksi',
        'kenapa hasilnya terindikasi', 'maksud hasil terindikasi apa', 'apakah ada penyakit di padi saya',
        'tolong jelaskan kondisi padi', 'bagaimana keadaan sawah saya', 'keadaan padi saya baik tidak', 'ringkasan hasil pemeriksaan',
        'kenapa daunnya ada bercak', 'apa yang salah dengan padi saya', 'mengapa padi ini sudah menguning',
        'kenapa daun padi menguning', 'padi menguning kenapa', 'kenapa daunnya kuning', 'apa diagnosis padi saya',
        'kena penyakit apa padi saya', 'tanaman saya terkena apa', 'apa hasil scan padi saya',
    ],
    'info_penyakit': [
        'apa itu blas', 'apa itu penyakit blast', 'blas itu apa', 'jelaskan tentang hawar daun bakteri', 'apa itu kresek',
        'tungro itu penyakit apa', 'apa itu bercak cokelat', 'gejala blas seperti apa', 'ciri ciri tungro',
        'tanda tanda hawar daun bakteri', 'bagaimana gejala bercak cokelat', 'penyebab blas apa', 'apa penyebab tungro',
        'hawar daun bakteri disebabkan oleh apa', 'bercak cokelat disebabkan apa', 'kenapa padi bisa terkena blas',
        'penyakit ini disebabkan apa', 'apa penyebab penyakit ini', 'penyakit ini apa', 'jelaskan penyakit ini',
        'bagaimana penyakit ini menyebar', 'apakah tungro menular', 'bagaimana blas menyebar', 'penularan hawar daun bakteri lewat apa',
        'apa itu wereng hijau', 'jamur penyebab blas', 'apakah bercak cokelat karena jamur', 'kondisi apa yang memicu blas',
        'tungro disebabkan virus ya', 'informasi tentang penyakit tungro', 'ceritakan tentang penyakit blas',
        'bedanya blas dan bercak cokelat apa', 'seperti apa daun yang terkena hawar', 'gejala penyakitnya apa saja',
        'apa itu patah leher pada padi', 'jelaskan gejalanya', 'penyebabnya apa',
    ],
    'penanganan': [
        'bagaimana cara mengatasinya', 'cara mengatasi blas', 'obatnya apa', 'obat untuk hawar daun bakteri apa',
        'bagaimana cara mengendalikan tungro', 'pengendalian bercak cokelat', 'apa yang harus saya lakukan',
        'apa yang harus dilakukan sekarang', 'solusinya apa', 'langkah penanganan apa saja', 'harus disemprot apa',
        'fungisida apa yang cocok', 'bagaimana mengobati padi yang sakit', 'tanaman yang terkena tungro diapakan',
        'apakah perlu dicabut', 'bagaimana menangani penyakit ini', 'cara membasmi penyakit blas', 'tindakan apa yang perlu diambil',
        'rekomendasi penanganan', 'saran untuk padi saya', 'apa saran kamu', 'bagaimana mengobati hawar daun', 'bisa diobati tidak',
        'apakah bisa disembuhkan', 'pestisida apa yang dipakai', 'cara menyelamatkan padi saya', 'penanganan cepat untuk padi sakit',
        'apa obat penyakit ini', 'bagaimana mengatasi daun bercak', 'cara mengatasi kresek', 'perlu disemprot bakterisida tidak',
        'bagaimana mengatasi wereng hijau', 'apa yang harus saya semprotkan', 'mengatasi penyakit padi bagaimana',
        'langkah pertama yang harus dilakukan', 'cara mengobatinya',
        'obat penyakit blas apa', 'obat yang cocok untuk tungro', 'apa obatnya', 'cara mengobati bercak cokelat', 'apa yang harus dilakukan pada tanaman yang terkena', 'harus melakukan apa sekarang',
    ],
    'pencegahan': [
        'bagaimana cara mencegahnya', 'cara mencegah blas', 'pencegahan tungro bagaimana', 'agar tidak terkena lagi bagaimana',
        'supaya padi tidak terkena penyakit', 'bagaimana mencegah penyakit di musim tanam berikutnya', 'tips mencegah hawar daun bakteri',
        'langkah pencegahan bercak cokelat', 'bagaimana supaya tidak menular ke petak lain', 'cara menghindari penyakit padi',
        'varietas tahan apa yang disarankan', 'pencegahan untuk musim depan', 'apa yang harus dilakukan agar tidak kambuh',
        'bagaimana menjaga padi tetap sehat', 'cara mencegah serangan penyakit', 'mencegah tungro menyebar',
        'bagaimana mencegah wereng hijau datang', 'agar blas tidak muncul lagi', 'tindakan preventif apa', 'perawatan supaya tidak sakit',
        'persiapan lahan agar bebas penyakit', 'benih yang baik untuk mencegah penyakit', 'apakah perlu masa bera',
        'kapan sebaiknya tanam serempak', 'bagaimana menjaga kebersihan sawah agar tidak ada penyakit', 'cara mencegahnya',
    ],
    'lingkungan': [
        'bagaimana kondisi lingkungan', 'bagaimana kondisi lingkungan sekarang', 'data sensor sekarang', 'berapa suhu sekarang',
        'suhu udara berapa', 'ph tanah berapa', 'berapa ph tanah saya', 'kelembapan tanah berapa', 'berapa kelembapan udara',
        'apakah lingkungan ideal', 'apakah suhu normal', 'apakah ph tanah normal', 'ph tanah saya asam tidak', 'kondisi tanah bagaimana',
        'sensor menunjukkan apa', 'nilai sensor terbaru', 'apakah kelembapan tanah cukup', 'cuaca di sawah bagaimana',
        'panas tidak di sawah', 'lembap tidak tanahnya', 'apakah ada sensor yang di luar batas', 'kenapa ph tanah rendah',
        'apa arti ph tanah', 'ph tanah ideal berapa', 'suhu ideal untuk padi berapa', 'kelembapan ideal berapa',
        'keadaan tanah sekarang', 'data iot terbaru', 'monitoring lingkungan', 'apakah sensor masih terhubung',
        'kapan data sensor terakhir', 'suhu terlalu panas tidak', 'tanah terlalu asam ya', 'bagaimana dengan ph tanah',
        'tolong cek kondisi lingkungan', 'berapa suhunya',
    ],
    'pengairan': [
        'perlu pengairan', 'perlu pengairan tidak', 'apakah sawah perlu diairi', 'kapan harus mengairi sawah',
        'berapa tinggi genangan air', 'perlu disiram tidak', 'tanahnya kering perlu air', 'apakah air di sawah cukup',
        'kapan menghentikan pengairan', 'apakah sawah harus digenangi terus', 'pengaturan air yang baik bagaimana',
        'sawah saya kebanyakan air', 'air terlalu banyak bagaimana', 'apakah perlu dikeringkan', 'irigasi bagaimana',
        'jadwal pengairan padi', 'sistem pengairan berselang', 'perlu buang air dari sawah', 'drainase sawah',
        'kapan sawah dikeringkan sebelum panen', 'padi kekurangan air', 'berapa cm air yang dibutuhkan', 'tanah retak perlu diairi',
        'apakah genangan bagus untuk padi', 'harus tambah air atau tidak', 'perlu diairi tidak',
        'kapan sawah dikeringkan', 'apakah perlu tambah air', 'air sawah kurang',
    ],
    'panen': [
        'kapan waktu panen', 'kapan panen', 'kapan padi bisa dipanen', 'berapa lama lagi panen', 'sudah siap panen belum',
        'umur padi saya berapa', 'padi saya fase apa', 'fase pertumbuhan padi sekarang', 'berapa hari lagi panen',
        'apakah sudah waktunya panen', 'tanda padi siap panen', 'kematangan padi berapa persen', 'bulirnya sudah matang belum',
        'perkiraan panen kapan', 'padi sudah menguning siap dipanen', 'berapa hst padi saya', 'panen bulan ini atau depan',
        'estimasi waktu panen', 'gabah sudah tua belum', 'kapan sebaiknya memanen', 'jadwal panen',
        'fase pengisian bulir sampai kapan', 'masih fase vegetatif ya', 'berapa minggu lagi panen', 'apakah malai sudah merunduk',
    ],
    'keyakinan': [
        'seberapa yakin hasilnya', 'apakah hasil scan akurat', 'hasilnya benar tidak', 'seberapa akurat deteksinya',
        'apakah bisa salah', 'kenapa hasilnya tidak pasti', 'kenapa belum dapat dipastikan', 'tingkat keyakinan artinya apa',
        'keyakinan sedang maksudnya apa', 'model apa yang digunakan', 'bagaimana cara kerja deteksi', 'apakah ai nya bisa dipercaya',
        'apakah perlu scan ulang', 'kenapa hasilnya berbeda dari sebelumnya', 'akurasi model berapa', 'dari mana hasil ini',
        'bagaimana sistem menentukan penyakit', 'yolo dan cnn itu apa', 'kenapa model belum sepakat', 'apakah hasil ini pasti',
        'hasilnya meragukan', 'apakah saya harus percaya hasil ini', 'yakin tidak hasilnya',
        'tingkat akurasi deteksi', 'apakah deteksi ini tepat', 'seberapa bisa dipercaya hasil scan', 'kok bisa hasilnya tidak yakin', 'apakah model bisa keliru', 'model ai nya apa', 'keyakinan rendah artinya', 'apakah hasilnya meyakinkan',
    ],
    'riwayat': [
        'riwayat scan saya', 'lihat riwayat pemeriksaan', 'hasil scan sebelumnya apa', 'berapa kali saya scan', 'scan terakhir kapan',
        'bandingkan dengan scan kemarin', 'apakah kondisinya membaik', 'tren kesehatan padi', 'berapa kali blas terdeteksi',
        'penyakit yang paling sering muncul', '3 scan terakhir', 'riwayat 5 pemeriksaan terakhir', 'apakah ada perubahan dari minggu lalu',
        'kondisi padi memburuk tidak', 'catatan pemeriksaan sebelumnya', 'histori scan', 'sudah berapa kali terindikasi penyakit',
        'perkembangan padi saya', 'skor kesehatan sebelumnya berapa', 'pemeriksaan pertama kapan', 'ringkasan riwayat',
        'apakah penyakitnya muncul lagi', 'riwayat pemeriksaan',
        'riwayat scan sebelumnya', 'berapa kali sudah scan', 'apakah kondisinya lebih baik dari sebelumnya', 'tampilkan riwayat',
    ],
    'risiko': [
        'ada risiko hama', 'apakah ada risiko penyakit', 'risiko penyakit dengan kondisi sekarang',
        'apakah cuaca sekarang mendukung penyakit', 'apakah bisa menular ke tanaman lain', 'apakah berbahaya', 'seberapa parah',
        'apakah gagal panen', 'apakah akan menyebar', 'potensi serangan penyakit', 'lingkungan sekarang rawan blas tidak',
        'kemungkinan terkena hawar daun bakteri', 'apakah ada hama di sawah', 'hama apa yang perlu diwaspadai',
        'seberapa berbahaya tungro', 'apakah kondisi ini rawan', 'waspada penyakit apa', 'apakah penyakit ini merugikan hasil panen',
        'berpengaruh ke hasil panen tidak', 'tingkat bahaya penyakit ini', 'risiko wereng hijau', 'apakah lembap begini rawan penyakit',
        'peluang penyakit muncul', 'ancaman penyakit minggu ini', 'risiko hama',
        'apakah penyakitnya bisa menyebar ke petak lain', 'apakah ada bahaya untuk panen', 'seberapa besar risiko penyakit', 'apakah kondisi sawah rawan penyakit', 'potensi hama di sawah', 'apakah cuaca mendukung serangan penyakit',
    ],
    'pemupukan': [
        'pupuk apa yang cocok', 'perlu dipupuk tidak', 'bagaimana pemupukan yang tepat', 'berapa dosis pupuk urea',
        'apakah pupuk nitrogen berpengaruh', 'pupuk untuk padi yang terkena blas', 'apakah perlu kapur dolomit',
        'tanah asam perlu dikapur', 'kapan waktu pemupukan', 'pupuk kalium untuk apa', 'kekurangan unsur hara', 'pemupukan berimbang',
        'apakah terlalu banyak urea', 'jenis pupuk untuk bercak cokelat', 'nutrisi tanah kurang', 'pupuk organik atau kimia',
        'silika untuk padi', 'cara memperbaiki kesuburan tanah', 'apakah perlu pupuk tambahan', 'pupuk npk', 'tanah kurang subur',
        'pemupukan susulan kapan',
        'pupuk apa yang dibutuhkan padi', 'apakah perlu tambah pupuk', 'kapur untuk tanah asam', 'dosis pupuk yang tepat', 'pupuk nitrogen berlebihan', 'perlu pupuk silika tidak',
    ],
}

# ----------------------------------------------------------------------------- basis pengetahuan (sumber dicantumkan)
pengetahuan = {
    'versi': 'kb_v1',
    'sumber': [
        'PhilRice. Major diseases of the rice plant in the Philippines (2023).',
        'Pacific Pests, Pathogens, Weeds & Pesticides: Rice blast (252), Rice bacterial leaf blight (418), Rice brown leaf spot (427).',
    ],
    'penyakit': {
        'Blast': {
            'nama': 'Blas',
            'patogen': 'jamur Magnaporthe oryzae (nama lain Pyricularia oryzae)',
            'gejala': [
                'Bercak berbentuk belah ketupat/elips dengan bagian tengah abu-abu keputihan dan tepi cokelat; bercak dapat menyatu sehingga daun mengering.',
                'Leher malai dapat membusuk sehingga malai patah (patah leher) dan bulir hampa atau setengah isi.',
                'Buku batang dapat membusuk, menghitam, lalu patah.',
            ],
            'kondisi': [
                'Kelembapan udara sangat tinggi dan daun basah lama (embun atau gerimis berkepanjangan).',
                'Suhu sekitar 24–28 °C.',
                'Tanah kering/aerobik (kekurangan air).',
                'Pemupukan nitrogen berlebih atau diberikan sekaligus.',
            ],
            'penyebaran': 'Spora terbawa angin dan air irigasi, serta bertahan pada jerami, tunggul, benih terinfeksi, dan rumput inang.',
            'pengendalian': [
                'Musnahkan sisa tanaman dan tunggul yang terinfeksi.',
                'Hindari pemupukan nitrogen berlebih dan berikan nitrogen secara bertahap.',
                'Hindari kekeringan; atur pengairan agar tanaman tidak stres air.',
                'Bila serangan meluas, gunakan fungisida terdaftar sesuai anjuran penyuluh dan ikuti petunjuk label.',
            ],
            'pencegahan': [
                'Tanam varietas tahan blas.',
                'Hindari jarak tanam terlalu rapat.',
                'Gunakan benih sehat dan lakukan perlakuan benih sebelum semai.',
                'Tanam serempak dengan petani di sekitar lahan.',
            ],
            'pemupukan': [
                'Hindari nitrogen berlebih; bagi pemupukan nitrogen menjadi beberapa kali.',
                'Penambahan silika ke tanah dapat membantu ketahanan tanaman.',
            ],
            'faktor_sensor': [
                {'param': 'hum', 'min': 90, 'teks': 'kelembapan udara sangat tinggi'},
                {'param': 'temp', 'min': 24, 'max': 28, 'teks': 'suhu dalam rentang 24–28 °C'},
                {'param': 'soil', 'max': 40, 'teks': 'tanah kering'},
            ],
        },
        'Blight': {
            'nama': 'Hawar Daun Bakteri',
            'patogen': 'bakteri Xanthomonas oryzae pv. oryzae',
            'gejala': [
                'Garis kebasahan pada tepi daun bagian atas yang berubah kuning hingga putih keabu-abuan dengan tepi bergelombang, dimulai dari ujung daun.',
                'Pada bibit atau tanaman muda, daun layu dan tanaman dapat mati (kresek).',
                'Kadang muncul tetesan eksudat bakteri seperti susu yang mengering menjadi kerak.',
            ],
            'kondisi': [
                'Suhu 25–34 °C dengan kelembapan udara di atas 70%.',
                'Lahan tergenang terus-menerus serta hujan disertai angin.',
                'Nitrogen berlebih atau kekurangan fosfor/kalium.',
                'Luka pada akar dan daun, misalnya akibat memotong ujung bibit.',
            ],
            'penyebaran': 'Bakteri menyebar melalui air irigasi atau genangan, percikan hujan berangin, dan benih, serta bertahan pada gulma dan sisa tanaman.',
            'pengendalian': [
                'Hindari genangan terus-menerus; pertahankan tinggi air sekitar 2–3 cm dan perbaiki drainase.',
                'Hindari pemupukan nitrogen berlebih.',
                'Kurangi pelukaan tanaman dan bersihkan gulma secara rutin.',
                'Bakterisida tembaga dan antibiotik mahal dan belum terbukti efektif, jadi utamakan pengelolaan budidaya dan konsultasikan dengan penyuluh.',
            ],
            'pencegahan': [
                'Gunakan varietas tahan dan benih dari tanaman sehat.',
                'Saat pindah tanam, cabut bibit dengan akar utuh dan jangan memotong daun bibit.',
                'Setelah panen, benamkan jerami/tunggul dan keringkan lahan selama bera.',
            ],
            'pemupukan': [
                'Hindari nitrogen berlebih; pastikan fosfor dan kalium tidak kurang.',
            ],
            'faktor_sensor': [
                {'param': 'temp', 'min': 25, 'max': 34, 'teks': 'suhu dalam rentang 25–34 °C'},
                {'param': 'hum', 'min': 70, 'teks': 'kelembapan udara di atas 70%'},
                {'param': 'soil', 'min': 85, 'teks': 'lahan sangat basah/tergenang'},
            ],
        },
        'Brown Spot': {
            'nama': 'Bercak Cokelat',
            'patogen': 'jamur Bipolaris oryzae (Cochliobolus miyabeanus)',
            'gejala': [
                'Bercak bulat hingga lonjong berwarna cokelat tua dengan bagian tengah cokelat muda atau abu-abu, panjang hingga sekitar 10 mm.',
                'Pada gabah muncul bercak cokelat sehingga bulir tidak terisi sempurna.',
            ],
            'kondisi': [
                'Kelembapan udara di atas 85% selama beberapa hari dengan suhu 20–30 °C.',
                'Tanah kurang subur (kekurangan N, P, K, dan kemungkinan silika atau mangan).',
                'Lebih berat pada lahan kering dibanding sawah tergenang.',
            ],
            'penyebaran': 'Spora terbawa angin; jarak jauh melalui benih terinfeksi; bertahan pada sisa tanaman dan rumput liar.',
            'pengendalian': [
                'Lakukan uji hara tanah, lalu pupuk sesuai dosis rekomendasi.',
                'Fungisida dipertimbangkan setelah kekurangan hara diperbaiki; gunakan produk terdaftar sesuai anjuran penyuluh dan petunjuk label.',
                'Musnahkan atau benamkan jerami dan sisa tanaman setelah panen.',
            ],
            'pencegahan': [
                'Gunakan benih sehat; rendam benih dalam air panas 53–54 °C selama 10–12 menit sebelum semai.',
                'Jaga kesuburan tanah dengan pemupukan berimbang.',
                'Gunakan varietas tahan yang dianjurkan penyuluh setempat.',
            ],
            'pemupukan': [
                'Penyakit ini berkaitan dengan tanah kurang subur: lakukan uji tanah dan pemupukan berimbang (N, P, K).',
                'Perhatikan kecukupan silika dan mangan.',
            ],
            'faktor_sensor': [
                {'param': 'hum', 'min': 85, 'teks': 'kelembapan udara di atas 85%'},
                {'param': 'temp', 'min': 20, 'max': 30, 'teks': 'suhu dalam rentang 20–30 °C'},
            ],
        },
        'Tungro': {
            'nama': 'Tungro',
            'patogen': 'virus tungro yang ditularkan oleh wereng hijau',
            'gejala': [
                'Daun muda belang; daun tua berwarna kuning hingga kuning-oranye.',
                'Tanaman kerdil dan jumlah anakan sedikit berkurang.',
                'Tanaman sakit awalnya tersebar acak, lalu mengelompok di sekitar sumber infeksi.',
            ],
            'kondisi': [
                'Varietas rentan dan adanya wereng hijau di lahan.',
                'Tanam tidak serempak atau terus-menerus tanpa masa bera.',
                'Tanaman pada fase vegetatif hingga anakan.',
            ],
            'penyebaran': 'Ditularkan oleh wereng hijau dari tanaman sakit ke tanaman sehat; risikonya tidak ditentukan oleh data suhu, pH, atau kelembapan.',
            'pengendalian': [
                'Cabut dan musnahkan tanaman bergejala sedini mungkin.',
                'Pantau dan kendalikan populasi wereng hijau sesuai anjuran penyuluh.',
                'Bajak lahan yang terserang berat.',
            ],
            'pencegahan': [
                'Tanam serempak dan beri masa bera sekitar 1 bulan di area terdampak.',
                'Gunakan varietas tahan dan lakukan pergiliran varietas.',
                'Periksa gejala sejak persemaian dan awal pertumbuhan.',
            ],
            'pemupukan': [
                'Pemupukan tidak menyembuhkan tungro; utamakan pencabutan tanaman sakit dan pengendalian wereng hijau.',
            ],
            'faktor_sensor': [],
        },
    },
    'umum': {
        'pencegahan': [
            'Gunakan benih sehat dan varietas tahan.',
            'Hindari pemupukan nitrogen berlebih dan jarak tanam terlalu rapat.',
            'Bersihkan gulma dan sisa tanaman terinfeksi setelah panen.',
            'Lakukan scan rutin agar gejala terdeteksi lebih awal.',
        ],
        'pemupukan': [
            'Gunakan pemupukan berimbang sesuai rekomendasi setempat (sebaiknya berdasarkan uji tanah).',
            'Dosis pupuk bergantung pada kondisi lahan dan varietas; konsultasikan dengan penyuluh.',
        ],
        'ph_asam': 'pH tanah asam: pertimbangkan pengapuran (dolomit) sesuai anjuran penyuluh.',
        'ph_basa': 'pH tanah di atas batas ideal: konsultasikan perbaikan tanah dengan penyuluh.',
    },
}

def dump(name, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print('tulis', p, p.stat().st_size, 'byte')

dump('nlp_lexicon.json', {
    'versi': 'lex_v1', 'normalisasi': normalisasi, 'stopwords': stopwords, 'kata_dasar': kata_dasar,
    'entitas': entitas, 'kata_lanjutan': kata_lanjutan, 'kata_umum': kata_umum,
})
contoh = {
    'kondisi_tanaman': 'Bagaimana kondisi padi saya?', 'info_penyakit': 'Apa gejala blas?',
    'penanganan': 'Bagaimana cara mengatasinya?', 'pencegahan': 'Bagaimana cara mencegahnya?',
    'lingkungan': 'Berapa pH tanah sekarang?', 'pengairan': 'Perlu pengairan?', 'panen': 'Kapan waktu panen?',
    'keyakinan': 'Seberapa yakin hasilnya?', 'riwayat': 'Bagaimana riwayat scan saya?', 'risiko': 'Ada risiko hama?',
    'pemupukan': 'Pupuk apa yang cocok?', 'bantuan': 'Apa yang bisa kamu lakukan?',
}
dump('nlp_corpus.json', {'versi': 'nlp_v1', 'intents': korpus, 'contoh': contoh})
dump('nlp_knowledge.json', pengetahuan)
print('contoh latih:', sum(len(v) for v in korpus.values()), 'intent:', len(korpus))
