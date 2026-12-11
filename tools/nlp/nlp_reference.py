# Referensi Python untuk lib/nlp/*.dart (Ask AgroLens). Logika HARUS identik dengan versi Dart:
# vektor uji (test/vectors/nlp_vectors.json) dibuat dari file ini lalu dicocokkan oleh `flutter test`.
import json, math, re
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path

TOKEN_RE = re.compile(r'[a-z]+|[0-9]+(?:[.,][0-9]+)?')
REPEAT_RE = re.compile(r'([a-z])\1{2,}')  # 'halooo' -> 'halo'
ALPHA_RE = re.compile(r'^[a-z]+$')
DISEASES = ['Blast', 'Blight', 'Brown Spot', 'Tungro']
PARAM_ORDER = ['temp', 'ph', 'soil', 'hum']
ENTITY_TYPES = ['penyakit', 'parameter', 'aspek']
MASKED = {'penyakit': 'ent_penyakit', 'parameter': 'ent_parameter'}  # delexicalization

# Ambang keputusan (dikalibrasi dengan evaluate.py)
ALPHA = 0.1          # Laplace/Lidstone smoothing Naive Bayes
MIN_CONF = 0.45      # di bawah ini dianggap tidak dipahami
MIN_COVERAGE = 0.5   # minimal porsi kata isi yang dikenal model
CARRY_CONF = 0.75    # kalimat berpenanda lanjutan ('kalau ...') di bawah ini memakai intent sebelumnya
CARRY_INTENTS = {'info_penyakit', 'penanganan', 'pencegahan', 'lingkungan', 'risiko', 'pemupukan', 'riwayat'}
DISEASE_INTENTS = {'info_penyakit', 'penanganan', 'pencegahan', 'pemupukan', 'risiko'}
MAX_HISTORY_TURNS = 6

PREFIX_RULES = [
    ('memper', ['']), ('meng', ['', 'k']), ('meny', ['s']), ('mem', ['p', '']), ('men', ['', 't']), ('me', ['']),
    ('peng', ['', 'k']), ('peny', ['s']), ('pem', ['p', '']), ('pen', ['', 't']), ('per', ['']), ('pe', ['']),
    ('ber', ['']), ('be', ['']), ('ter', ['']), ('di', ['']), ('ke', ['']), ('se', ['']),
    ('nge', ['']), ('ng', ['', 'k']), ('ny', ['s', 'c']),  # bentuk lisan: ngobatin, nyiram, ngecek
]
PARTICLES = ['lah', 'kah', 'tah', 'pun']
POSSESSIVES = ['nya', 'ku', 'mu']
DERIVATIONAL = ['kan', 'an', 'i', 'in']  # -in: bentuk lisan (obatin, keringin)


def osa_distance(a, b):
    """Optimal string alignment (Damerau-Levenshtein terbatas)."""
    la, lb = len(a), len(b)
    d = [[0] * (lb + 1) for _ in range(la + 1)]
    for i in range(la + 1):
        d[i][0] = i
    for j in range(lb + 1):
        d[0][j] = j
    for i in range(1, la + 1):
        for j in range(1, lb + 1):
            cost = 0 if a[i - 1] == b[j - 1] else 1
            v = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
            if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
                v = min(v, d[i - 2][j - 2] + 1)
            d[i][j] = v
    return d[la][lb]


class Stemmer:
    """Stemmer bahasa Indonesia berbasis kamus (penyederhanaan Nazief-Adriani)."""

    def __init__(self, roots):
        self.roots = set(roots)
        self.cache = {}

    def stem(self, w):
        if w in self.cache:
            return self.cache[w]
        r = self._stem(w)
        self.cache[w] = r
        return r

    def _stem(self, w):
        if len(w) <= 3 or w in self.roots or not ALPHA_RE.match(w):
            return w
        s = w
        for suf in PARTICLES:
            if s.endswith(suf) and len(s) - len(suf) >= 3:
                s = s[:-len(suf)]
                break
        if s in self.roots:
            return s
        for suf in POSSESSIVES:
            if s.endswith(suf) and len(s) - len(suf) >= 3:
                s = s[:-len(suf)]
                break
        if s in self.roots:
            return s
        bases = [s]
        for suf in DERIVATIONAL:
            if s.endswith(suf) and len(s) - len(suf) >= 3:
                bases.append(s[:-len(suf)])
        for b in bases:
            if b in self.roots:
                return b
        for b in bases:
            r = self._strip_prefix(b, 0)
            if r is not None:
                return r
        return s

    def _strip_prefix(self, b, depth):
        for p, recodes in PREFIX_RULES:
            if not b.startswith(p) or len(b) - len(p) < 2:
                continue
            rest = b[len(p):]
            for rc in recodes:
                c = rc + rest
                if len(c) < 3:
                    continue
                if c in self.roots:
                    return c
                if depth < 1:
                    r = self._strip_prefix(c, depth + 1)
                    if r is not None:
                        return r
        return None


class Processed:
    def __init__(self, tokens, stems, content_idx):
        self.tokens = tokens            # token ternormalisasi
        self.stems = stems              # kata dasar per token
        self.content_idx = content_idx  # indeks token isi (bukan stopword/angka)


class Preprocessor:
    def __init__(self, lexicon, corpus_texts):
        self.norm = lexicon['normalisasi']
        self.stop = set(lexicon['stopwords'])
        self.generic = set(lexicon['kata_umum'])
        base = set(lexicon['kata_dasar'])
        base_stemmer = Stemmer(base)
        roots = set(base)
        # kata pada sinonim entitas: masukkan bentuk dasarnya (atau kata itu sendiri bila tidak tereduksi)
        for typ in ENTITY_TYPES:
            for canon in sorted(lexicon['entitas'][typ]):
                for syn in lexicon['entitas'][typ][canon]:
                    for t in TOKEN_RE.findall(syn.lower()):
                        if ALPHA_RE.match(t):
                            r = base_stemmer.stem(t)
                            roots.add(r if r in base else t)
        self.stemmer = Stemmer(roots)
        self.roots = self.stemmer.roots
        # kosakata & frekuensi untuk koreksi ejaan
        freq = {}
        for text in corpus_texts:
            for t in self.normalize_tokens(text):
                freq[t] = freq.get(t, 0) + 1
        vocab = set(freq) | self.roots | self.stop
        for v in self.norm.values():
            vocab.update(v.split())
        self.freq = freq
        self.vocab = vocab
        self.vocab_sorted = sorted(w for w in vocab if len(w) >= 3 and ALPHA_RE.match(w))
        self.fuzzy_cache = {}

    def normalize_tokens(self, text):
        out = []
        for t in TOKEN_RE.findall(REPEAT_RE.sub(r'\1', text.lower())):
            rep = self.norm.get(t)
            if rep is not None:
                out.extend(rep.split())
            else:
                out.append(t)
        return out

    def correct(self, t):
        if t in self.fuzzy_cache:
            return self.fuzzy_cache[t]
        res = t
        if len(t) >= 6 and ALPHA_RE.match(t) and t not in self.vocab and self.stemmer.stem(t) not in self.roots:
            maxd = 1 if len(t) <= 8 else 2
            best, best_key = None, None
            for w in self.vocab_sorted:
                if w[0] != t[0] or abs(len(w) - len(t)) > maxd:
                    continue
                d = osa_distance(t, w)
                if d > maxd:
                    continue
                key = (d, -self.freq.get(w, 0), w)
                if best_key is None or key < best_key:
                    best, best_key = w, key
            if best is not None:
                res = best
        self.fuzzy_cache[t] = res
        return res

    def process(self, text, fuzzy=True):
        tokens = self.normalize_tokens(text)
        if fuzzy:
            tokens = [self.correct(t) for t in tokens]
        stems = [self.stemmer.stem(t) for t in tokens]
        content_idx = [i for i, t in enumerate(tokens) if t not in self.stop and ALPHA_RE.match(t)]
        return Processed(tokens, stems, content_idx)


class NaiveBayes:
    """Multinomial Naive Bayes + Lidstone smoothing (ALPHA)."""

    def __init__(self, docs):  # docs: list of (intent, features)
        self.classes = sorted({c for c, _ in docs})
        n = len(docs)
        counts = {c: {} for c in self.classes}
        totals = {c: 0 for c in self.classes}
        ndocs = {c: 0 for c in self.classes}
        vocab = set()
        for c, feats in docs:
            ndocs[c] += 1
            for f in feats:
                counts[c][f] = counts[c].get(f, 0) + 1
                totals[c] += 1
                vocab.add(f)
        self.vocab = vocab
        v = len(vocab)
        self.log_prior = {c: math.log(ndocs[c] / n) for c in self.classes}
        self.log_lik = {c: {f: math.log((counts[c].get(f, 0) + ALPHA) / (totals[c] + ALPHA * v)) for f in vocab} for c in self.classes}

    def predict(self, feats):
        known = [f for f in feats if f in self.vocab]
        scores = {}
        for c in self.classes:
            s = self.log_prior[c]
            ll = self.log_lik[c]
            for f in known:
                s += ll[f]
            scores[c] = s
        m = max(scores.values())
        ex = {c: math.exp(scores[c] - m) for c in self.classes}
        z = 0.0
        for c in self.classes:
            z += ex[c]
        probs = {c: ex[c] / z for c in self.classes}
        ranking = sorted(self.classes, key=lambda c: (-probs[c], c))
        return ranking, probs, known


class Entities:
    def __init__(self):
        self.diseases, self.params, self.aspects = [], [], []
        self.number = None
        self.covered = set()
        self.spans = {}  # indeks awal -> (tipe, panjang)

    def as_dict(self):
        return {'penyakit': self.diseases, 'parameter': self.params, 'aspek': self.aspects, 'jumlah': self.number}


class Engine:
    def __init__(self, lexicon, corpus, knowledge):
        self.lex, self.corpus, self.kb = lexicon, corpus, knowledge
        texts = [t for ex in corpus['intents'].values() for t in ex]
        self.pre = Preprocessor(lexicon, texts)
        self._build_patterns()
        docs = []
        for intent in sorted(corpus['intents']):
            for t in corpus['intents'][intent]:
                p = self.pre.process(t, fuzzy=False)
                docs.append((intent, self.features(p, self.extract(p))))
        self.nb = NaiveBayes(docs)

    def _build_patterns(self):
        lexicon = self.lex
        # sinonim entitas -> urutan kata dasar
        ents = []
        for typ in ENTITY_TYPES:
            for canon, syns in lexicon['entitas'][typ].items():
                for syn in syns:
                    p = self.pre.process(syn, fuzzy=False)
                    if p.stems:
                        ents.append((typ, canon, tuple(p.stems), syn))
        ents.sort(key=lambda e: (-len(e[2]), ENTITY_TYPES.index(e[0]), e[1], e[3]))
        self.entity_patterns = ents
        self.follow = [tuple(self.pre.process(k, fuzzy=False).stems) for k in lexicon['kata_lanjutan']]

    # ------------------------------------------------------------------ NLU
    def masked_content(self, proc, ents):
        """Kata isi dengan entitas penyakit/parameter diganti penanda (delexicalization)."""
        out = []
        content = set(proc.content_idx)
        i = 0
        while i < len(proc.tokens):
            span = ents.spans.get(i)
            if span is not None and span[0] in MASKED:
                out.append(MASKED[span[0]])
                i += span[1]
                continue
            if i in content:
                out.append(proc.stems[i])
            i += 1
        return out

    def features(self, proc, ents):
        c = self.masked_content(proc, ents)
        return c + [c[i] + '_' + c[i + 1] for i in range(len(c) - 1)]

    def coverage(self, proc):
        words = sorted({proc.stems[i] for i in proc.content_idx if proc.stems[i] not in self.pre.generic and proc.tokens[i] not in self.pre.generic})
        if not words:
            return 1.0
        known = 0
        for w in words:
            if w in self.nb.vocab or w in self.pre.roots:
                known += 1
        return known / len(words)

    def extract(self, proc):
        e = Entities()
        stems = proc.stems
        i = 0
        while i < len(stems):
            hit = None
            for typ, canon, pat, _ in self.entity_patterns:
                if tuple(stems[i:i + len(pat)]) == pat:
                    hit = (typ, canon, len(pat))
                    break
            if hit is None:
                i += 1
                continue
            typ, canon, n = hit
            lst = e.diseases if typ == 'penyakit' else (e.params if typ == 'parameter' else e.aspects)
            if canon not in lst:
                lst.append(canon)
            for k in range(i, i + n):
                e.covered.add(k)
            e.spans[i] = (typ, n)
            i += n
        for t in proc.tokens:
            if re.match(r'^[0-9]+$', t):
                v = int(t)
                if 1 <= v <= 50:
                    e.number = v
                    break
        return e

    def understand(self, text):
        proc = self.pre.process(text)
        ents = self.extract(proc)
        feats = self.features(proc, ents)
        cov = self.coverage(proc)
        if feats:
            ranking, probs, known = self.nb.predict(feats)
        else:
            ranking, probs, known = [], {}, []
        top = ranking[0] if ranking else None
        conf = probs[top] if top else 0.0
        accepted = top is not None and len(known) > 0 and conf >= MIN_CONF and cov >= MIN_COVERAGE
        return {
            'proc': proc, 'ents': ents, 'features': feats, 'ranking': ranking, 'probs': probs, 'coverage': cov,
            'top': top, 'conf': conf, 'accepted': accepted,
        }

    def _starts_follow(self, proc):
        for pat in self.follow:
            if tuple(proc.stems[:len(pat)]) == pat:
                return True
        return False

    def step(self, text, state):
        """Satu giliran pengguna: NLU + konteks dialog. Mengembalikan (hasil, state_baru)."""
        u = self.understand(text)
        proc, ents = u['proc'], u['ents']
        intent = u['top'] if u['accepted'] else None
        source = 'model' if intent else 'tidak_dipahami'
        non_entity = [i for i in proc.content_idx if i not in ents.covered]
        prev = state.get('intent')
        has_ent = bool(ents.diseases or ents.params or ents.aspects)
        # pertanyaan lanjutan pendek ("kalau tungro?", "penyebarannya?") memakai intent sebelumnya,
        # kecuali model sudah yakin pada intent lain dan kalimatnya punya kata isi sendiri
        if prev in CARRY_INTENTS and has_ent and len(non_entity) <= 2 and \
                (intent is None or len(non_entity) == 0 or (self._starts_follow(proc) and u['conf'] < CARRY_CONF)):
            if intent != prev:
                intent, source = prev, 'konteks'
        diseases, dsrc = list(ents.diseases), 'pertanyaan' if ents.diseases else None
        if not diseases and intent in DISEASE_INTENTS and state.get('diseases'):
            diseases, dsrc = list(state['diseases']), 'percakapan'
        params = list(ents.params)
        if not params and intent == 'lingkungan' and source == 'konteks' and state.get('params'):
            params = list(state['params'])
        new_state = dict(state)
        if intent is not None:
            new_state['intent'] = intent
        if ents.diseases:
            new_state['diseases'] = list(ents.diseases)
        if ents.params:
            new_state['params'] = list(ents.params)
        res = {
            'text': text, 'tokens': proc.tokens, 'stems': proc.stems, 'features': u['features'],
            'intent': intent, 'source': source, 'conf': u['conf'], 'coverage': u['coverage'],
            'ranking': u['ranking'][:3], 'probs': u['probs'], 'entities': ents.as_dict(),
            'diseases': diseases, 'disease_source': dsrc, 'params': params,
        }
        return res, new_state

    def analyze(self, text, history_user_msgs):
        state = {}
        for m in history_user_msgs[-MAX_HISTORY_TURNS:]:
            _, state = self.step(m, state)
        return self.step(text, state)

    # ------------------------------------------------------------------ NLG
    def respond(self, text, history_user_msgs, ctx):
        nlu, _ = self.analyze(text, history_user_msgs)
        return nlu, Generator(self.kb, self.corpus).generate(nlu, ctx)


# ============================================================================ NLG
MON = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des']
DISCLAIMER = 'Informasi ini bersifat pendukung, bukan pengganti pemeriksaan penyuluh atau ahli pertanian.'


def rnd(x):
    """Pembulatan setengah menjauhi nol (= num.round() di Dart)."""
    return int(math.floor(abs(x) + 0.5)) * (1 if x >= 0 else -1)


def fixed1(x):
    """= toStringAsFixed(1) di Dart, koma sebagai desimal."""
    q = Decimal(x).quantize(Decimal('0.1'), rounding=ROUND_HALF_UP)
    return str(q).replace('.', ',')


def two(n):
    return str(n).rjust(2, '0')


def fmt_when(t, now):
    hm = f'{two(t["hour"])}.{two(t["minute"])}'
    d = (t['year'], t['month'], t['day'])
    if d == (now['year'], now['month'], now['day']):
        return f'hari ini {hm}'
    if d == (now['yy'], now['ym'], now['yd']):
        return f'kemarin {hm}'
    return f'{t["day"]} {MON[t["month"] - 1]} {t["year"]} {hm}'


def fmt_value(p, metric):
    k, v = p['key'], p['value']
    if k == 'temp':
        return f'{rnd(v)} °C' if metric else f'{rnd(v * 9 / 5 + 32)} °F'
    if k == 'ph':
        return fixed1(v)
    return f'{rnd(v)} %'


def bullets(items):
    return '\n'.join('• ' + s for s in items)


class Generator:
    def __init__(self, kb, corpus):
        self.kb = kb
        self.contoh = corpus.get('contoh', {})

    def name(self, d):
        return self.kb['penyakit'][d]['nama'] if d in self.kb['penyakit'] else d

    def names_list(self):
        n = [self.name(d) for d in DISEASES]
        return ', '.join(n[:-1]) + ', dan ' + n[-1]

    def sensor(self, ctx, key):
        for p in ctx['sensor']['params']:
            if p['key'] == key:
                return p
        return None

    def status_of(self, p):
        if p['value'] < p['lo']:
            return 'rendah'
        if p['value'] > p['hi']:
            return 'tinggi'
        return 'ideal'

    def scan_disease(self, ctx):
        s = ctx['scan']
        if s['available'] and s['label'] in DISEASES and s['status'] in ('terindikasi', 'waspada'):
            return s['label']
        return None

    def when(self, ctx):
        s = ctx['scan']
        return fmt_when(s['time'], ctx['now']) if s.get('time') else 'terbaru'

    def fresh_note(self, ctx):
        sn = ctx['sensor']
        when = fmt_when(sn['time'], ctx['now']) if sn.get('time') else '-'
        if sn['fresh']:
            return f'Data sensor terbaru ({when}).'
        return f'Data sensor terakhir ({when}) belum diperbarui, jadi nilainya mungkin sudah berubah.'

    def met_factors(self, ctx, d):
        met = []
        for f in self.kb['penyakit'][d]['faktor_sensor']:
            p = self.sensor(ctx, f['param'])
            if p is None:
                continue
            v = p['value']
            ok = True
            if 'min' in f and v < f['min']:
                ok = False
            if 'max' in f and v > f['max']:
                ok = False
            if ok:
                met.append(f'{f["teks"]} ({fmt_value(p, ctx["sensor"]["metric"])})')
        return met

    def resolve_diseases(self, nlu, ctx):
        if nlu['diseases']:
            return nlu['diseases'], nlu['disease_source']
        sd = self.scan_disease(ctx)
        if sd and nlu['intent'] in DISEASE_INTENTS:
            return [sd], 'hasil_scan'
        return [], None

    # ------------------------------------------------------------------
    def generate(self, nlu, ctx):
        intent = nlu['intent']
        fn = getattr(self, 'r_' + intent, None) if intent else None
        if fn is None:
            return self.r_fallback(nlu, ctx)
        return fn(nlu, ctx)

    def r_fallback(self, nlu, ctx):
        out = ['Maaf, saya belum memahami pertanyaan itu.']
        sug = [c for c in nlu['ranking'][:2] if nlu['probs'].get(c, 0.0) >= 0.15 and c in self.contoh]
        if sug and nlu['coverage'] > 0:
            out.append('Mungkin maksud Anda:\n' + bullets([f'"{self.contoh[c]}"' for c in sug]))
        out.append('Saya dapat menjawab seputar hasil scan, penyakit padi, data sensor, pengairan, pemupukan, waktu panen, dan riwayat pemeriksaan.')
        return '\n'.join(out)

    def r_sapaan(self, nlu, ctx):
        s = ctx['scan']
        out = 'Halo! Saya Ask AgroLens, asisten untuk memahami hasil scan dan kondisi lahan Anda.'
        if s['available']:
            out += f' Scan terakhir ({self.when(ctx)}): {s["title"]}.'
        return out + ' Silakan tanyakan kondisi padi, penyakit, data sensor, pengairan, atau waktu panen.'

    def r_terima_kasih(self, nlu, ctx):
        sd = self.scan_disease(ctx)
        if sd:
            return f'Sama-sama! Lakukan scan ulang 2–3 hari lagi untuk memantau perkembangan {self.name(sd).lower()}.'
        return 'Sama-sama! Lakukan scan rutin agar perubahan kondisi padi cepat terpantau.'

    def r_bantuan(self, nlu, ctx):
        return ('Saya dapat membantu menjelaskan:\n' + bullets([
            'Hasil scan, misalnya "bagaimana kondisi padi saya?"',
            f'Penyakit {self.names_list()}, misalnya "apa gejala blas?"',
            'Penanganan dan pencegahan, misalnya "cara mengatasi tungro?"',
            'Data sensor, misalnya "berapa pH tanah?"',
            'Pengairan, pemupukan, waktu panen, dan riwayat scan.',
        ]) + '\nJawaban disusun dari hasil scan, data sensor, dan riwayat Anda sebagai informasi pendukung.')

    def r_kondisi_tanaman(self, nlu, ctx):
        s = ctx['scan']
        if not s['available']:
            return ('Belum ada hasil scan yang bisa saya jelaskan. Buka menu Scan dan arahkan kamera ke daun padi; '
                    'hasilnya tersimpan otomatis ke Riwayat dan dapat saya bahas di sini.')
        out = [f'Hasil scan {self.when(ctx)}: {s["title"]}.']
        st = s['status']
        if st is None:
            out.append(f'Skor kesehatan {s["health"]}% dari analisis warna (mode simulasi, tanpa model AI).')
        elif st == 'terindikasi':
            lv = f' dengan keyakinan {s["level"]}' if s['level'] else ''
            out.append(f'Model mendeteksi gejala {self.name(s["label"]).lower()}{lv} (skor kesehatan {s["health"]}%).')
        elif st == 'sehat':
            out.append(f'Tidak terdeteksi gejala penyakit; daun tampak sehat (skor kesehatan {s["health"]}%).')
        elif st == 'waspada':
            out.append(f'Sebagian besar daun tampak sehat, tetapi ada area dengan gejala penyakit (skor kesehatan {s["health"]}%).')
        else:
            out.append('Model belum yakin dengan objek di kamera, jadi hasilnya belum dapat dipastikan.')
        if s['detections'] > 0 and s['top_conf'] is not None:
            out.append(f'Area terdeteksi: {s["detections"]} (keyakinan tertinggi {rnd(s["top_conf"] * 100)}%).')
        out.append(f'Perkiraan fase: {s["phase"].lower()} (warna kuning ±{s["maturity"]}%).')
        if 'kuning' in nlu['stems'] and s['label'] in ('Tungro', 'Blight') and st in ('terindikasi', 'waspada'):
            out.append(f'Daun menguning juga merupakan gejala {self.name(s["label"]).lower()}, jadi warna kuning belum tentu tanda padi matang.')
        if s['note']:
            note = s['note'].strip()
            out.append(f'Catatan: {note}' + ('' if note.endswith('.') else '.'))
        if s['advice']:
            out.append(f'Saran: {s["advice"]}')
        out.append(DISCLAIMER)
        return '\n'.join(out)

    def r_info_penyakit(self, nlu, ctx):
        ds, src = self.resolve_diseases(nlu, ctx)
        if not ds:
            return (f'AgroLens saat ini mengenali 4 penyakit padi: {self.names_list()}. '
                    'Sebutkan salah satunya, misalnya "apa gejala blas?"')
        aspects = nlu['entities']['aspek'] or ['penyebab', 'gejala']
        out = []
        if src == 'hasil_scan':
            out.append(f'Berdasarkan scan terakhir ({ctx["scan"]["title"]}):')
        for d in ds[:2]:
            k = self.kb['penyakit'][d]
            out.append(f'{k["nama"]} disebabkan oleh {k["patogen"]}.')
            if 'gejala' in aspects:
                out.append('Gejala:\n' + bullets(k['gejala']))
            if 'penyebab' in aspects:
                out.append('Kondisi yang mendukung:\n' + bullets(k['kondisi']))
            if 'penyebaran' in aspects:
                out.append(f'Penyebaran: {k["penyebaran"]}')
        out.append('Sumber: PhilRice dan Pacific Pests (IRRI).')
        return '\n'.join(out)

    def r_penanganan(self, nlu, ctx):
        ds, src = self.resolve_diseases(nlu, ctx)
        s = ctx['scan']
        if not ds:
            if s['available'] and s['status'] == 'sehat':
                return ('Scan terakhir tidak menunjukkan gejala penyakit, jadi belum perlu tindakan pengendalian. Langkah pencegahan umum:\n'
                        + bullets(self.kb['umum']['pencegahan']))
            if s['available'] and s['status'] == 'tidak_pasti':
                return ('Hasil scan terakhir belum dapat dipastikan. Lakukan scan ulang lebih dekat ke daun dengan cahaya cukup '
                        'sebelum menentukan tindakan pengendalian.')
            return f'Penyakit apa yang ingin ditangani? AgroLens mengenali {self.names_list()}.'
        out = []
        if src == 'hasil_scan':
            out.append(f'Berdasarkan scan terakhir ({s["title"]}):')
        for d in ds[:2]:
            k = self.kb['penyakit'][d]
            out.append(f'Penanganan {k["nama"].lower()}:\n' + bullets(k['pengendalian']))
            met = self.met_factors(ctx, d)
            if met:
                out.append('Data sensor saat ini yang mendukung penyakit ini: ' + '; '.join(met) + '.')
        out.append(DISCLAIMER)
        return '\n'.join(out)

    def r_pencegahan(self, nlu, ctx):
        ds, src = self.resolve_diseases(nlu, ctx)
        if not ds:
            return 'Langkah pencegahan umum penyakit padi:\n' + bullets(self.kb['umum']['pencegahan'])
        out = []
        for d in ds[:2]:
            k = self.kb['penyakit'][d]
            out.append(f'Pencegahan {k["nama"].lower()}:\n' + bullets(k['pencegahan']))
        return '\n'.join(out)

    def r_pemupukan(self, nlu, ctx):
        ds, src = self.resolve_diseases(nlu, ctx)
        out = []
        if ds:
            for d in ds[:2]:
                k = self.kb['penyakit'][d]
                out.append(f'Terkait {k["nama"].lower()}:\n' + bullets(k['pemupukan']))
        else:
            out.append('Panduan umum pemupukan:\n' + bullets(self.kb['umum']['pemupukan']))
        ph = self.sensor(ctx, 'ph')
        if ph is None:
            out.append('Data pH tanah tidak tersedia, jadi kebutuhan pengapuran belum bisa dinilai.')
        else:
            v, ideal = fixed1(ph['value']), ph['ideal']
            st = self.status_of(ph)
            if st == 'rendah':
                out.append(f'pH tanah saat ini {v} (di bawah ideal {ideal}). {self.kb["umum"]["ph_asam"]}')
            elif st == 'tinggi':
                out.append(f'pH tanah saat ini {v} (di atas ideal {ideal}). {self.kb["umum"]["ph_basa"]}')
            else:
                out.append(f'pH tanah saat ini {v}, masih dalam rentang ideal {ideal}.')
        out.append('Dosis pasti bergantung pada uji tanah dan varietas; konsultasikan dengan penyuluh.')
        return '\n'.join(out)

    def r_lingkungan(self, nlu, ctx):
        sn = ctx['sensor']
        if not sn['params']:
            return ('Data sensor belum tersedia. Pastikan perangkat IoT aktif dan terhubung, lalu coba lagi. '
                    'Tanpa data sensor, penilaian hanya berdasarkan hasil scan.')
        req = []
        for p in nlu['params']:
            for k in (['soil', 'hum'] if p == 'lembap' else [p]):
                if k not in req:
                    req.append(k)
        keys = [k for k in PARAM_ORDER if (not req or k in req)]
        out = [self.fresh_note(ctx)]
        lines, recs = [], []
        missing = []
        for k in keys:
            p = self.sensor(ctx, k)
            if p is None:
                if req:
                    missing.append(k)
                continue
            st = self.status_of(p)
            val = fmt_value(p, sn['metric'])
            if st == 'ideal':
                lines.append(f'{p["label"]}: {val} (ideal)')
            else:
                lines.append(f'{p["label"]}: {val} ({"di bawah" if st == "rendah" else "di atas"} ideal {p["ideal"]})')
            rec = self.env_rec(k, st)
            if rec:
                recs.append(rec)
        if lines:
            out.append(bullets(lines))
        for k in missing:
            out.append(f'Sensor {LABELS[k]} tidak aktif atau belum mengirim data.')
        if lines:
            out.append(' '.join(recs) if recs else 'Semua parameter yang ditanyakan berada dalam batas ideal.')
        return '\n'.join(out)

    def env_rec(self, k, st):
        if st == 'ideal':
            return None
        if k == 'ph':
            return self.kb['umum']['ph_asam'] if st == 'rendah' else self.kb['umum']['ph_basa']
        if k == 'soil':
            return 'Tanah mulai kering; pertimbangkan menambah pengairan.' if st == 'rendah' else 'Tanah sangat basah; periksa saluran drainase.'
        if k == 'temp':
            return 'Suhu di atas ideal; pastikan tanaman tidak kekurangan air.' if st == 'tinggi' else 'Suhu di bawah ideal; pantau pertumbuhan tanaman.'
        if k == 'hum':
            return 'Kelembapan udara tinggi dapat mendukung penyakit jamur; lakukan scan rutin.' if st == 'tinggi' else 'Kelembapan udara rendah; pantau kecukupan air.'
        return None

    def r_pengairan(self, nlu, ctx):
        s = ctx['scan']
        soil = self.sensor(ctx, 'soil')
        out = []
        if soil is None:
            out.append('Sensor kelembapan tanah tidak tersedia, jadi saran berikut belum memakai data lapangan.')
            st = None
        else:
            st = self.status_of(soil)
            out.append(f'Kelembapan tanah saat ini {fmt_value(soil, True)} (ideal {soil["ideal"]}). {self.fresh_note(ctx)}')
        if s['available'] and s['maturity'] >= 85:
            out.append('Padi mendekati panen: hentikan pengairan menjelang panen agar gabah kering merata.')
        elif st == 'rendah':
            out.append('Tanah mulai kering: tambah pengairan hingga genangan dangkal (±3–5 cm).')
        elif st == 'tinggi':
            out.append('Tanah sangat basah: kurangi genangan dan perbaiki saluran drainase.')
        else:
            out.append('Jaga genangan dangkal (±3–5 cm) sesuai fase tanaman.')
        ds = nlu['diseases'] or ([self.scan_disease(ctx)] if self.scan_disease(ctx) else [])
        if 'Blight' in ds:
            out.append('Karena terkait hawar daun bakteri, hindari genangan terus-menerus; pertahankan air sekitar 2–3 cm.')
        if 'Blast' in ds:
            out.append('Karena terkait blas, jangan biarkan tanah kekeringan.')
        return '\n'.join(out)

    def r_panen(self, nlu, ctx):
        s = ctx['scan']
        hst = ctx['days_since_planting']
        if not s['available']:
            return (f'Umur tanaman ±{hst} hari setelah tanam (dari tanggal tanam di Akun). '
                    'Lakukan scan agar fase dan kematangan bulir dapat diperkirakan.')
        out = [f'Umur tanaman ±{hst} hari setelah tanam. Dari scan {self.when(ctx)}, fase {s["phase"].lower()} dengan warna kuning ±{s["maturity"]}%.',
               f'{s["harvest"]}. Perkiraan ini dapat bergeser sesuai varietas dan cuaca.']
        if s['label'] in ('Tungro', 'Blight') and s['status'] in ('terindikasi', 'waspada'):
            out.append(f'Catatan: daun menguning pada {self.name(s["label"]).lower()} bukan tanda matang; pastikan yang menguning adalah bulir.')
        return '\n'.join(out)

    def r_keyakinan(self, nlu, ctx):
        s = ctx['scan']
        if not s['available']:
            return 'Belum ada hasil scan yang dapat dinilai keyakinannya.'
        if s['status'] is None:
            return ('Hasil ini berasal dari mode simulasi (analisis warna), bukan model AI, sehingga hanya perkiraan kasar.\n' + DISCLAIMER)
        if s['level']:
            out = [f'Hasil "{s["title"]}" memiliki tingkat keyakinan {s["level"]}.']
        else:
            out = [f'Hasil "{s["title"]}" diambil dari Riwayat; tingkat keyakinannya tampil di layar Scan saat pemeriksaan.']
        if s['detections'] > 0 and s['top_conf'] is not None:
            out.append(f'Keyakinan deteksi tertinggi {rnd(s["top_conf"] * 100)}% dari {s["detections"]} area terdeteksi.')
        out.append('Cara kerja: YOLO memastikan ada tanaman padi dan menandai bercak. Untuk foto sawah (kanopi), jenis kondisi '
                   'ditentukan CNN yang dilatih pada foto sawah; untuk close-up daun dipakai hasil YOLO. Hasil disimpan setelah stabil sekitar 1,5 detik.')
        if s['status'] == 'tidak_pasti':
            out.append('Hasil belum pasti karena model deteksi belum menemukan gejala yang jelas. Scan ulang lebih dekat ke satu daun dengan cahaya cukup.')
        elif s['level'] in ('rendah', 'sedang'):
            out.append('Untuk memastikan, lakukan scan ulang dari sudut lain.')
        out.append(f'Model: {s["model"]}.')
        out.append(DISCLAIMER)
        return '\n'.join(out)

    def r_riwayat(self, nlu, ctx):
        h = ctx['history']
        if not h:
            return 'Belum ada riwayat pemeriksaan. Hasil scan yang tervalidasi akan tersimpan otomatis.'
        n = min(nlu['entities']['jumlah'] or 5, len(h))
        out = [f'Ada {len(h)} pemeriksaan tersimpan. {n} terakhir:']
        out.append(bullets([f'{fmt_when(r["time"], ctx["now"])}: {r["title"]} (skor {r["score"]}%)' for r in h[:n]]))
        if len(h) >= 2:
            cur, prev = h[0]['score'], h[1]['score']
            kata = 'membaik' if cur > prev else ('menurun' if cur < prev else 'stabil')
            out.append(f'Dibanding pemeriksaan sebelumnya, skor kesehatan {kata} ({prev}% → {cur}%).')
        counts = []
        for d in DISEASES:
            c = sum(1 for r in h if r['label'] == d)
            if c:
                counts.append(f'{self.name(d)} {c}×')
        asked = nlu['diseases']
        if asked:
            for d in asked:
                c = sum(1 for r in h if r['label'] == d)
                out.append(f'{self.name(d)} terdeteksi {c} kali dari {len(h)} pemeriksaan.')
        elif counts:
            out.append('Penyakit di riwayat: ' + ', '.join(counts) + '.')
        else:
            out.append('Belum ada penyakit yang terdeteksi di riwayat.')
        return '\n'.join(out)

    def r_risiko(self, nlu, ctx):
        s = ctx['scan']
        out = []
        if 'hama' in nlu['stems'] or 'wereng' in nlu['stems']:
            out.append('Model AgroLens mendeteksi gejala 4 penyakit, belum mendeteksi serangga hama secara langsung. '
                       'Wereng hijau (penular tungro) perlu dipantau langsung di lahan.')
        sd = self.scan_disease(ctx)
        if sd:
            lv = f' (keyakinan {s["level"]})' if s['level'] else ''
            # status 'waspada' = istilah PHM "dugaan": belum dikonfirmasi kedua model, jadi bukan "terindikasi"
            what = 'menunjukkan dugaan' if s['status'] == 'waspada' else 'terindikasi'
            out.append(f'Scan terakhir {what} {self.name(sd).lower()}{lv}. {self.kb["penyakit"][sd]["penyebaran"]}')
            # tingkat risiko yang sama dengan kartu hasil scan (PHM v5)
            if s.get('risk') in ('rendah', 'sedang', 'tinggi'):
                out.append(f'Tingkat risiko pada hasil scan itu: {s["risk"]}.')
        elif s['available'] and s['status'] == 'sehat':
            out.append('Scan terakhir tidak menunjukkan gejala penyakit.')
        if not ctx['sensor']['params']:
            out.append('Data sensor tidak tersedia, jadi risiko dari kondisi lingkungan belum bisa dinilai.')
        else:
            explicit = nlu['entities']['penyakit']
            targets = explicit or DISEASES
            lines, evaluated, any_met = [], [], False
            for d in targets:
                facs = self.kb['penyakit'][d]['faktor_sensor']
                if not facs:
                    if explicit:
                        lines.append(f'{self.name(d)}: risikonya tidak dapat dinilai dari sensor karena ditularkan wereng hijau.')
                    continue
                evaluated.append(self.name(d).lower())
                met = self.met_factors(ctx, d)
                if met:
                    any_met = True
                    lines.append(f'{self.name(d)}: kondisi mendukung, yaitu ' + '; '.join(met) + '.')
            out.append(self.fresh_note(ctx))
            if lines:
                out.append(bullets(lines))
            if not any_met and evaluated:
                out.append('Data sensor saat ini tidak menunjukkan kondisi yang mendukung ' + ', '.join(evaluated) + '.')
        out.append('Penilaian ini adalah indikasi awal berdasarkan literatur, bukan kepastian.')
        return '\n'.join(out)


LABELS = {'temp': 'suhu udara', 'ph': 'pH tanah', 'soil': 'kelembapan tanah', 'hum': 'kelembapan udara'}


def load_engine(assets_dir):
    d = Path(assets_dir)
    j = lambda n: json.loads((d / n).read_text(encoding='utf-8'))
    return Engine(j('nlp_lexicon.json'), j('nlp_corpus.json'), j('nlp_knowledge.json'))
