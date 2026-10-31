# Membuat test/vectors/nlp_vectors.json dari nlp_reference.py (referensi yang sudah diuji di Python).
# Jalankan: python tools/nlp/make_nlp_vectors.py
import datetime as dt, json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import nlp_reference as R
import evaluate as E

ROOT = Path(__file__).resolve().parents[2]
ASSETS = str(ROOT / 'assets' / 'nlp')
OUT = str(ROOT / 'test' / 'vectors' / 'nlp_vectors.json')
eng = R.load_engine(ASSETS)
gen = R.Generator(eng.kb, eng.corpus)

SPECS = {'temp': ('Suhu udara', '24–32 °C', 24, 32), 'ph': ('pH tanah', '5,5–7,0', 5.5, 7.0),
         'soil': ('Kelembapan tanah', '50–80 %', 50, 80), 'hum': ('Kelembapan udara', '60–90 %', 60, 90)}


def iso(d):
    return d.strftime('%Y-%m-%dT%H:%M:%S') if d else None


def tdict(s):
    d = dt.datetime.fromisoformat(s)
    return {'year': d.year, 'month': d.month, 'day': d.day, 'hour': d.hour, 'minute': d.minute}


def to_py(c):
    """Konteks kanonik (JSON, sama dengan yang dibaca Dart) -> dict untuk Generator Python."""
    now = dt.datetime.fromisoformat(c['now'])
    y = now - dt.timedelta(days=1)
    nd = tdict(c['now']); nd.update({'yy': y.year, 'ym': y.month, 'yd': y.day})
    s = dict(c['scan']); s['time'] = tdict(s['time']) if s.get('time') else None
    sn = dict(c['sensor']); sn['time'] = tdict(sn['time']) if sn.get('time') else None
    h = [dict(r, time=tdict(r['time'])) for r in c['history']]
    return {'scan': s, 'sensor': sn, 'history': h, 'now': nd, 'days_since_planting': c['hst']}


def scan(available=True, status=None, label=None, title='', level=None, health=0, maturity=0, note='', advice=None,
         detections=0, top_conf=None, time=None, model='YOLO26n v1 + MobileNetV3 v1 · PHM v2'):
    if not available:
        return {'available': False, 'status': None, 'label': None, 'title': '', 'level': None, 'health': 0, 'maturity': 0,
                'phase': '', 'harvest': '', 'note': '', 'advice': None, 'detections': 0, 'top_conf': None, 'time': None, 'model': ''}
    phase = 'Pemasakan' if maturity >= 85 else ('Pengisian bulir' if maturity >= 50 else 'Vegetatif')
    harvest = 'Panen ±7-10 hari' if maturity >= 85 else ('Panen ±3-4 minggu' if maturity >= 50 else 'Panen >1 bulan')
    return {'available': True, 'status': status, 'label': label, 'title': title, 'level': level, 'health': health,
            'maturity': maturity, 'phase': phase, 'harvest': harvest, 'note': note, 'advice': advice,
            'detections': detections, 'top_conf': top_conf, 'time': iso(time), 'model': model}


def sensor(values, fresh=True, time=None, metric=True):
    params = []
    for k in ['temp', 'ph', 'soil', 'hum']:
        if k in values:
            lab, ideal, lo, hi = SPECS[k]
            params.append({'key': k, 'label': lab, 'ideal': ideal, 'lo': lo, 'hi': hi, 'value': values[k]})
    return {'params': params, 'fresh': fresh, 'time': iso(time), 'metric': metric}


D = dt.datetime
CONTEXTS = {
    'blas_lengkap': {
        'scan': scan(status='terindikasi', label='Blast', title='Terindikasi Blas', level='sedang', health=38, maturity=42,
                     note='Keyakinan sedang (62%, kedua model sepakat). Terdeteksi 4 bercak pada tampilan kamera (sedang)',
                     advice='Hindari pemupukan nitrogen berlebih. Atur pengairan dan hindari jarak tanam terlalu rapat.',
                     detections=4, top_conf=0.71, time=D(2026, 10, 31, 10, 5)),
        'sensor': sensor({'temp': 27.4, 'ph': 5.1, 'soil': 36.0, 'hum': 93.0}, True, D(2026, 10, 31, 11, 29)),
        'history': [{'time': iso(D(2026, 10, 31, 10, 5)), 'title': 'Terindikasi Blas', 'score': 38, 'label': 'Blast'},
                    {'time': iso(D(2026, 10, 30, 16, 0)), 'title': 'Tanaman tampak sehat', 'score': 92, 'label': 'Healthy'},
                    {'time': iso(D(2026, 10, 25, 9, 0)), 'title': 'Terindikasi Blas', 'score': 55, 'label': 'Blast'}],
        'now': iso(D(2026, 10, 31, 11, 30)), 'hst': 60,
    },
    'sehat_fahrenheit': {
        'scan': scan(status='sehat', label='Healthy', title='Tanaman tampak sehat', level='tinggi', health=91, maturity=88,
                     note='Keyakinan tinggi (91%, kedua model sepakat)', advice=None, detections=2, top_conf=0.93,
                     time=D(2026, 10, 30, 7, 45)),
        'sensor': sensor({'temp': 29.6, 'ph': 6.4, 'soil': 66.0, 'hum': 78.0}, False, D(2026, 10, 30, 7, 40), metric=False),
        'history': [{'time': iso(D(2026, 10, 30, 7, 45)), 'title': 'Tanaman tampak sehat', 'score': 91, 'label': 'Healthy'},
                    {'time': iso(D(2026, 10, 20, 8, 0)), 'title': 'Tanaman tampak sehat', 'score': 91, 'label': 'Healthy'}],
        'now': iso(D(2026, 10, 31, 9, 0)), 'hst': 98,
    },
    'kosong': {
        'scan': scan(available=False), 'sensor': sensor({}, False, None), 'history': [],
        'now': iso(D(2026, 11, 1, 0, 30)), 'hst': 12,
    },
    'riwayat_tungro': {
        # dibuka dari Utama: data dari Riwayat (level tidak tersimpan)
        'scan': scan(status='terindikasi', label='Tungro', title='Terindikasi Tungro', level=None, health=44, maturity=55,
                     note='Keyakinan sedang (58%, model belum sepakat). Tungro ditularkan oleh wereng hijau; data sensor tidak menentukan risiko tungro.',
                     advice='Cabut dan musnahkan tanaman bergejala sedini mungkin.', detections=1, top_conf=0.64,
                     time=D(2026, 10, 28, 15, 12)),
        'sensor': sensor({'ph': 7.6, 'soil': 88.0}, True, D(2026, 10, 31, 8, 0)),
        'history': [{'time': iso(D(2026, 10, 28, 15, 12)), 'title': 'Terindikasi Tungro', 'score': 44, 'label': 'Tungro'}],
        'now': iso(D(2026, 10, 31, 8, 1)), 'hst': 45,
    },
    'simulasi_hawar': {
        'scan': scan(status=None, label=None, title='Scan padi – pengisian bulir', level=None, health=82, maturity=63,
                     note='Sebagian bulir mulai menguning (±63%). Tidak ada bercak penyakit.', time=D(2026, 10, 31, 6, 0)),
        'sensor': sensor({'temp': 33.2, 'hum': 85.5, 'soil': 90.0}, True, D(2026, 10, 31, 6, 1)),
        'history': [{'time': iso(D(2026, 10, 31, 6, 0)), 'title': 'Scan padi – pengisian bulir', 'score': 82, 'label': None},
                    {'time': iso(D(2026, 10, 29, 6, 0)), 'title': 'Scan padi – pengisian bulir', 'score': 85, 'label': None}],
        'now': iso(D(2026, 10, 31, 6, 5)), 'hst': 75,
    },
}

CONVERSATIONS = {
    'blas_lengkap': ['Bagaimana kondisi padi ini?', 'apa itu blas?', 'kalau tungro?', 'cara mengatasinya', 'obat blas apa ya min',
                     'berapa ph tanah?', 'kalau suhu?', 'perlu pengairan?', 'Ada risiko hama?', 'pupuk apa yang cocok',
                     'kapan panen', 'seberapa yakin hasilnya', 'riwayat 2 scan terakhir', 'berapa kali blas terdeteksi',
                     'makasih min', 'siapa presiden indonesia', 'halo', 'gejala hawar daun bakteri seperti apa',
                     'bagaimana penyebarannya', 'apakah tungro berbahaya', 'bagaimana kondisi lingkungan', 'kelembapan berapa'],
    'sehat_fahrenheit': ['Mengapa padi ini sudah menguning?', 'Kapan waktu panen?', 'Perlu pengairan?', 'Bagaimana kondisi lingkungan?',
                         'cara mengatasinya', 'cara mencegah penyakit padi', 'Ada risiko hama?', 'seberapa yakin hasilnya',
                         'riwayat scan saya', 'terima kasih', 'apa yang bisa kamu lakukan', 'resep nasi goreng'],
    'kosong': ['Bagaimana kondisi padi ini?', 'Kapan waktu panen?', 'berapa suhu sekarang', 'perlu pengairan?', 'pupuk apa yang cocok',
               'riwayat scan', 'seberapa yakin hasilnya', 'cara mengatasinya', 'apa itu penyakit ini', 'ada risiko penyakit?', 'halo'],
    'riwayat_tungro': ['Bagaimana kondisi padi ini?', 'kenapa daunnya kuning', 'penyebabnya apa', 'cara mengatasinya',
                       'gimana biar ga nular', 'Ada risiko hama?', 'Kapan waktu panen?', 'seberapa yakin hasilnya', 'ph tanah berapa',
                       'kalau kelembapan tanah?', 'perlu pengairan?', 'pupuk apa yang cocok', 'makasih'],
    'simulasi_hawar': ['Bagaimana kondisi padi ini?', 'seberapa yakin hasilnya', 'Ada risiko hama?', 'risiko hawar daun bakteri',
                       'perlu pengairan?', 'apa yang harus dilakukan', 'riwayat', 'Bagaimana kondisi lingkungan?', 'ph tanah berapa'],
}

PREPROCESS_TEXTS = sorted({t for _, t in E.HELDOUT} | set(E.OOD) | {
    'Kenapa daun padiku menguning??', 'pengairn sawah gmn', 'penyakitt blas', 'halooo min', 'gimana cara ngobatinnya',
    'Kelembaban tanahnya brp %?', 'pH 6,5 bagus gak', 'riwayat 3 scan terakhir', 'tungronya nular ga', 'Apa itu HDB?',
    'bercak coklat itu apa', 'suhu udara dan kelembapan udara', '', '!!!', '123',
})

STEMS = ['dilakukan', 'menghentikan', 'kemungkinan', 'berpengaruh', 'pengaturan', 'setelah', 'pengairan', 'menguning',
         'pengendalian', 'penyebaran', 'penularan', 'kelembapannya', 'dikeringkan', 'mengairi', 'pemupukan', 'pemeriksaan',
         'kesehatan', 'penanganan', 'pertumbuhan', 'tungronya', 'blasnya', 'padiku', 'sebaiknya', 'berapa', 'terima',
         'mencegahnya', 'mengatasinya', 'disemprotkan', 'kekurangan', 'menyelamatkan', 'disembuhkan', 'ngobatinnya', 'nyiram',
         'ngecek', 'nyemprot', 'ngatasin', 'dikeringin', 'menyebar', 'nyebarnya', 'menular', 'disebabkan', 'keasaman', 'lagi',
         'padi', 'sawahnya', 'tanamannya', 'kemarau', 'xyz']


def nlu_json(r):
    return {'intent': r['intent'], 'source': r['source'], 'conf': r['conf'], 'coverage': r['coverage'],
            'ranking': r['ranking'], 'entities': r['entities'], 'diseases': r['diseases'],
            'disease_source': r['disease_source'], 'params': r['params']}


def main():
    v = {'_catatan': 'Dibuat oleh tools/nlp/make_nlp_vectors.py dari nlp_reference.py. Jangan diedit manual.'}
    v['stem'] = [{'w': w, 'stem': eng.pre.stemmer.stem(w)} for w in STEMS]
    pre = []
    for t in PREPROCESS_TEXTS:
        p = eng.pre.process(t)
        ents = eng.extract(p)
        pre.append({'text': t, 'tokens': p.tokens, 'stems': p.stems, 'content_idx': p.content_idx,
                    'features': eng.features(p, ents), 'coverage': eng.coverage(p), 'entities': ents.as_dict()})
    v['preprocess'] = pre
    v['heldout'] = [{'text': t, 'intent': i} for i, t in E.HELDOUT]
    v['ood'] = E.OOD
    single = []
    for t in PREPROCESS_TEXTS:
        r, _ = eng.analyze(t, [])
        single.append(dict(nlu_json(r), text=t))
    v['nlu'] = single
    convs = []
    for name, qs in CONVERSATIONS.items():
        c = CONTEXTS[name]
        py = to_py(c)
        turns, hist = [], []
        for q in qs:
            r, _ = eng.analyze(q, hist)
            ans = gen.generate(r, py)
            turns.append({'q': q, 'nlu': nlu_json(r), 'answer': ans})
            hist.append(q)
        convs.append({'name': name, 'context': c, 'turns': turns})
    v['conversations'] = convs
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(v, f, ensure_ascii=False, indent=1)
        f.write('\n')
    n_turns = sum(len(c['turns']) for c in convs)
    print('tulis', OUT, '| stem', len(v['stem']), '| preprocess', len(pre), '| nlu', len(single), '| percakapan', len(convs), 'giliran', n_turns)


if __name__ == '__main__':
    main()
