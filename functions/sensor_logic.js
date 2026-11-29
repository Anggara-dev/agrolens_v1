// Logika peringatan sensor untuk push notification (tanpa Firebase, mudah dites).
// Batas ideal dan teks notifikasi sama dengan aplikasi (lib/data.dart sensorSpecs,
// lib/state.dart AppState.checkSensors) supaya notifikasi dari server dan dari aplikasi identik.
'use strict';

const SPECS = [
  { key: 'temp', lo: 24, hi: 32, id: 'Suhu udara', en: 'Air temperature', idealId: '24–32 °C', idealEn: '24–32 °C' },
  { key: 'ph', lo: 5.5, hi: 7.0, id: 'pH tanah', en: 'Soil pH', idealId: '5,5–7,0', idealEn: '5.5–7.0' },
  { key: 'soil', lo: 50, hi: 80, id: 'Kelembapan tanah', en: 'Soil moisture', idealId: '50–80 %', idealEn: '50–80 %' },
  { key: 'hum', lo: 60, hi: 90, id: 'Kelembapan udara', en: 'Air humidity', idealId: '60–90 %', idealEn: '60–90 %' },
];

/** Jeda minimum antar-notifikasi untuk satu sensor (nilai yang naik-turun di sekitar batas). */
const COOLDOWN_MS = 5 * 60 * 1000;

/** Alat dianggap terputus bila tidak mengirim data selama ini (aplikasi: 60 detik; server dicek tiap 5 menit). */
const OFFLINE_MS = 3 * 60 * 1000;

/** 'low' | 'high' | 'ok', atau null bila nilai tidak ada. */
function levelOf(spec, v) {
  if (typeof v !== 'number' || !Number.isFinite(v)) return null;
  if (v < spec.lo) return 'low';
  if (v > spec.hi) return 'high';
  return 'ok';
}

/** Nilai sensor seperti AppState.sv (satuan metrik). */
function fmtValue(key, v, lang) {
  if (key === 'temp') return `${Math.round(v)} °C`;
  if (key === 'ph') {
    const s = v.toFixed(1);
    return lang === 'en' ? s : s.replace('.', ',');
  }
  return `${Math.round(v)} %`;
}

/**
 * Perubahan status sensor yang perlu dikirim.
 * prev: { temp: {level, at}, ... } = status terakhir yang sudah diberitahukan ke pengguna.
 * Status awal dianggap 'ok', jadi nilai di luar batas pada bacaan pertama langsung diberitahukan.
 * Dalam [COOLDOWN_MS] setelah notifikasi, perubahan ditahan dan dinilai ulang pada bacaan berikutnya.
 * @returns {{events: {key, level, from, value}[], next: object}}
 */
function sensorTransitions(prev, reading, now, cooldownMs = COOLDOWN_MS) {
  const state = (prev && typeof prev === 'object') ? prev : {};
  const next = { ...state };
  const events = [];
  for (const spec of SPECS) {
    const v = reading ? reading[spec.key] : undefined;
    const level = levelOf(spec, v);
    if (level === null) continue;
    const p = state[spec.key] || { level: 'ok', at: 0 };
    if (level === p.level) continue;
    if (now - (p.at || 0) < cooldownMs) continue;
    events.push({ key: spec.key, level, from: p.level, value: v });
    next[spec.key] = { level, at: now };
  }
  return { events, next };
}

/** Judul & isi notifikasi sensor (sama dengan AppState.checkSensors). */
function sensorMessage(ev, lang) {
  const spec = SPECS.find((s) => s.key === ev.key);
  const en = lang === 'en';
  const txt = `${en ? spec.en : spec.id} ${fmtValue(ev.key, ev.value, lang)}`;
  if (ev.level === 'ok') {
    return { title: en ? `${txt} back to` : `${txt} kembali`, body: 'Optimal' };
  }
  const where = ev.level === 'low' ? (en ? 'below' : 'di bawah') : (en ? 'above' : 'di atas');
  return {
    title: `${txt}, ${where}`,
    body: en ? `the ideal range ${spec.idealEn}` : `batas ideal ${spec.idealId}`,
  };
}

/** Notifikasi status alat IoT (sama dengan aplikasi). */
function deviceMessage(online, lang) {
  const en = lang === 'en';
  return online
    ? { title: en ? 'IoT device reconnected' : 'Perangkat IoT terhubung kembali', body: en ? 'Sensor data is updating again' : 'Data sensor kembali diperbarui' }
    : { title: en ? 'IoT device disconnected' : 'Perangkat IoT terputus', body: en ? 'Sensor data is not updating. Check the power and Wi-Fi' : 'Data sensor tidak diperbarui. Periksa daya dan Wi-Fi' };
}

/** ts dari ESP32 boleh detik (NTP) atau milidetik; selain itu null (sama dengan parseTs di aplikasi). */
function tsMs(ts) {
  if (typeof ts !== 'number' || !(ts > 0)) return null;
  return ts < 1e12 ? ts * 1000 : ts;
}

/** Waktu terakhir alat terlihat: yang terbaru dari latest.ts dan status.lastSeen. */
function lastSeenMs(latest, status) {
  const a = tsMs(latest && latest.ts);
  const b = tsMs(status && status.lastSeen);
  if (a === null) return b;
  if (b === null) return a;
  return Math.max(a, b);
}

/** Alat online bila status.online tidak false dan masih mengirim data dalam [OFFLINE_MS]. */
function isOnline(latest, status, now, offlineMs = OFFLINE_MS) {
  const seen = lastSeenMs(latest, status);
  if (seen === null) return null; // belum pernah mengirim data: tidak dinilai
  if (status && status.online === false) return false;
  return now - seen < offlineMs;
}

/**
 * Token tujuan dari pushTokens/{uid}/{key} = {token, lang, sensor, sensors, device}.
 * kind 'sensor' + sensorKey: hanya pengguna yang mengaktifkan "Sensor di luar batas ideal" dan sensor itu.
 * @returns {{uid, key, token, lang}[]}
 */
function pickTokens(all, deviceId, kind, sensorKey) {
  const out = [];
  for (const [uid, entries] of Object.entries(all || {})) {
    for (const [key, e] of Object.entries(entries || {})) {
      if (!e || typeof e.token !== 'string' || !e.token) continue;
      if ((e.device || 'agrolens-01') !== deviceId) continue;
      if (kind === 'sensor') {
        if (e.sensor === false) continue;
        if (typeof e.sensors === 'string' && e.sensors && !e.sensors.split(',').includes(sensorKey)) continue;
      }
      out.push({ uid, key, token: e.token, lang: e.lang === 'en' ? 'en' : 'id' });
    }
  }
  return out;
}

/** Pesan FCM. tag sama dengan aplikasi (sensor_<key> / device) agar notifikasi tidak dobel. */
function fcmMessage(tokens, { title, body }, tag, action) {
  return {
    tokens,
    notification: { title, body },
    data: { action },
    android: {
      priority: 'high',
      notification: { tag, channelId: 'alerts', icon: 'ic_stat_agrolens', color: '#2E6B34' },
    },
  };
}

/** Kode error FCM yang berarti token sudah tidak berlaku (dihapus dari database). */
function isDeadToken(code) {
  return code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token' || code === 'messaging/invalid-argument';
}

module.exports = {
  SPECS, COOLDOWN_MS, OFFLINE_MS,
  levelOf, fmtValue, sensorTransitions, sensorMessage, deviceMessage,
  tsMs, lastSeenMs, isOnline, pickTokens, fcmMessage, isDeadToken,
};
