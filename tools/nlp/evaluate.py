# Evaluasi NLU Ask AgroLens: 5-fold CV (stratified), held-out (kalimat baru, typo, gaul), dan deteksi di luar topik.
import json, random, sys
from collections import Counter, defaultdict
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import nlp_reference as R

ASSETS = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).resolve().parents[2] / 'assets' / 'nlp')

# Kalimat uji yang TIDAK ada di korpus latih.
HELDOUT = [
    ('diagnosis', 'padiku kena penyakit apa ya'), ('diagnosis', 'apa penyakit yg nyerang padiku'),
    ('daftar_penyakit', 'penyakit padi ada brp jenis'), ('daftar_penyakit', 'apa aja penyakit yg bisa dideteksi'),
    ('varietas', 'padiku varietas apa'), ('varietas', 'ini jenis padi apa ya'),
    ('sapaan', 'hai min selamat siang'), ('sapaan', 'halooo'), ('sapaan', 'pagi agrolens'), ('sapaan', 'assalamualaikum min'),
    ('terima_kasih', 'makasih min'), ('terima_kasih', 'oke deh makasih infonya'), ('terima_kasih', 'siap paham'),
    ('terima_kasih', 'tq ya'),
    ('bantuan', 'kamu bisa bantu apa aja'), ('bantuan', 'cara pakai aplikasi gimana'), ('bantuan', 'apa saja fitur kamu'),
    ('bantuan', 'aku harus nanya apa'),
    ('kondisi_tanaman', 'gmn kondisi padiku'), ('kondisi_tanaman', 'padiku sehat gak'), ('kondisi_tanaman', 'hasil scan tadi apa artinya'),
    ('kondisi_tanaman', 'kenapa daun padiku kuning'), ('diagnosis', 'tanamanku kena penyakit apa'),
    ('kondisi_tanaman', 'skor kesehatannya berapa'), ('kondisi_tanaman', 'jelasin hasil deteksinya dong'),
    ('kondisi_tanaman', 'padi saya kenapa ya kok bercak'),
    ('info_penyakit', 'penyakit hawar itu apa sih'), ('info_penyakit', 'gejala tungro gimana'), ('info_penyakit', 'blas itu disebabkan apa'),
    ('info_penyakit', 'ciri ciri bercak coklat'), ('info_penyakit', 'tungro nular ga'), ('info_penyakit', 'apa itu penyakit kresek'),
    ('info_penyakit', 'penyebab penyakitnya apa ya'), ('info_penyakit', 'jelaskan gejala blast'),
    ('penanganan', 'obat blas apa ya min'), ('penanganan', 'cara ngatasin hawar daun'), ('penanganan', 'trus aku harus ngapain'),
    ('penanganan', 'solusi buat tungro apa'), ('penanganan', 'perlu disemprot fungisida gak'), ('penanganan', 'gmn cara ngobatinnya'),
    ('penanganan', 'tanaman yg kena tungro dicabut aja?'), ('penanganan', 'cara mengendalikan bercak coklat'),
    ('pencegahan', 'cara nyegah tungro'), ('pencegahan', 'gimana biar ga kena blas lagi'), ('pencegahan', 'tips pencegahan penyakit padi'),
    ('pencegahan', 'supaya musim depan aman dari hawar gimana'), ('pencegahan', 'cara mencegah penyakit padi'),
    ('lingkungan', 'brp ph tanahnya'), ('lingkungan', 'suhunya sekarang berapa'), ('lingkungan', 'kelembaban tanah gimana'),
    ('lingkungan', 'data sensornya gimana'), ('lingkungan', 'tanahnya asam gak'), ('lingkungan', 'kondisi lingkungan sawah sekarang'),
    ('lingkungan', 'kelembapan udaranya berapa persen'), ('lingkungan', 'apakah suhu udara ideal'),
    ('pengairan', 'perlu disiram gak sawahnya'), ('pengairan', 'airnya kurang ga'), ('pengairan', 'kapan sawah harus dikeringin'),
    ('pengairan', 'genangannya berapa cm'), ('pengairan', 'sawah perlu diairi sekarang'), ('pengairan', 'harus diairi atau dikeringkan'),
    ('panen', 'kpn panen nih'), ('panen', 'udah bisa dipanen belum'), ('panen', 'berapa hari lg panen'), ('panen', 'padi ku fase apa sekarang'),
    ('panen', 'kapan bisa panen padinya'), ('panen', 'umur padinya udah berapa hari'),
    ('keyakinan', 'yakin gak hasilnya'), ('keyakinan', 'akurat ga sih deteksinya'), ('keyakinan', 'kok hasilnya tidak pasti'),
    ('keyakinan', 'ai nya pake model apa'), ('keyakinan', 'bisa salah ga hasil scan nya'), ('keyakinan', 'keyakinan rendah maksudnya apa'),
    ('riwayat', 'riwayat scan ku'), ('riwayat', 'scan sebelumnya hasilnya apa'), ('riwayat', 'udah berapa kali scan'),
    ('riwayat', 'kondisinya membaik ga dari kemarin'), ('riwayat', 'tampilkan 3 riwayat terakhir'), ('riwayat', 'berapa kali tungro muncul'),
    ('risiko', 'ada potensi hama ga'), ('risiko', 'cuaca sekarang rawan penyakit gak'), ('risiko', 'bahaya ga penyakitnya'),
    ('risiko', 'bisa nyebar ke petak lain ga'), ('risiko', 'risiko blas dengan kondisi sekarang'), ('risiko', 'ngaruh ke hasil panen ga'),
    ('pemupukan', 'pupuk yg bagus apa'), ('pemupukan', 'perlu kapur gak tanahnya'), ('pemupukan', 'urea nya kebanyakan ga'),
    ('pemupukan', 'pupuk buat padi kena blas'), ('pemupukan', 'tanahnya kurang subur gimana'), ('pemupukan', 'kapan pemupukan susulan'),
]
OOD = ['siapa presiden indonesia', 'resep nasi goreng', 'main bola yuk', 'berapa harga emas hari ini', 'tolong buatkan puisi',
       'jam berapa sekarang', 'lagu favorit kamu apa', 'cara install whatsapp', 'aku lapar', 'film bagus apa ya',
       'cara membuat website', 'ibukota jepang apa', 'xyz qwerty', 'besok hujan tidak', 'harga hp terbaru']


def build(lex, corpus, kb, intents):
    c = dict(corpus)
    c['intents'] = intents
    return R.Engine(lex, c, kb)


def main():
    eng = R.load_engine(ASSETS)
    lex, corpus, kb = eng.lex, eng.corpus, eng.kb
    rep = {}

    # --- 5-fold stratified CV
    rnd = random.Random(42)
    folds = defaultdict(list)
    for intent in sorted(corpus['intents']):
        ex = list(corpus['intents'][intent])
        rnd.shuffle(ex)
        for i, t in enumerate(ex):
            folds[i % 5].append((intent, t))
    correct = total = 0
    per = Counter(); per_ok = Counter()
    for k in range(5):
        train = defaultdict(list)
        for j in range(5):
            if j != k:
                for intent, t in folds[j]:
                    train[intent].append(t)
        e = build(lex, corpus, kb, dict(train))
        for intent, t in folds[k]:
            u = e.understand(t)
            pred = u['top'] if u['accepted'] else None
            total += 1; per[intent] += 1
            if pred == intent:
                correct += 1; per_ok[intent] += 1
    rep['cv5_accuracy'] = round(correct / total, 4)
    rep['cv5_per_intent'] = {i: round(per_ok[i] / per[i], 3) for i in sorted(per)}

    # --- held-out
    conf = defaultdict(Counter)
    ok = 0
    errors = []
    for intent, t in HELDOUT:
        u = eng.understand(t)
        pred = u['top'] if u['accepted'] else None
        conf[intent][pred or 'tidak_dipahami'] += 1
        if pred == intent:
            ok += 1
        else:
            errors.append({'teks': t, 'harapan': intent, 'prediksi': pred, 'conf': round(u['conf'], 3),
                           'cov': round(u['coverage'], 2), 'token': u['proc'].tokens})
    rep['heldout_n'] = len(HELDOUT)
    rep['heldout_accuracy'] = round(ok / len(HELDOUT), 4)
    labels = sorted(corpus['intents'])
    tp = {l: conf[l][l] for l in labels}
    pred_tot = Counter()
    for l in labels:
        for p, n in conf[l].items():
            pred_tot[p] += n
    f1s = []
    for l in labels:
        sup = sum(conf[l].values())
        if sup == 0:
            continue
        prec = tp[l] / pred_tot[l] if pred_tot[l] else 0.0
        rec = tp[l] / sup
        f1s.append(0.0 if prec + rec == 0 else 2 * prec * rec / (prec + rec))
    rep['heldout_macro_f1'] = round(sum(f1s) / len(f1s), 4)
    rep['heldout_errors'] = errors

    # --- OOD
    rej = 0
    ood_det = []
    for t in OOD:
        u = eng.understand(t)
        if not u['accepted']:
            rej += 1
        else:
            ood_det.append({'teks': t, 'prediksi': u['top'], 'conf': round(u['conf'], 3), 'cov': round(u['coverage'], 2)})
    rep['ood_n'] = len(OOD)
    rep['ood_rejected'] = round(rej / len(OOD), 4)
    rep['ood_accepted_wrongly'] = ood_det
    rep['ambang'] = {'MIN_CONF': R.MIN_CONF, 'MIN_COVERAGE': R.MIN_COVERAGE, 'CARRY_CONF': R.CARRY_CONF}
    print(json.dumps(rep, ensure_ascii=False, indent=1))
    return rep


if __name__ == '__main__':
    main()
