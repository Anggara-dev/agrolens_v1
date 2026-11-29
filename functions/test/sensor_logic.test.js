// Uji logika push notification sensor & alat IoT. Jalankan: npm test
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const S = require('../sensor_logic');

const T0 = 1_800_000_000_000;
const ok = { temp: 28, ph: 6.2, soil: 65, hum: 75 };

test('batas ideal sama dengan aplikasi (inklusif)', () => {
  const ph = S.SPECS.find((s) => s.key === 'ph');
  assert.equal(S.levelOf(ph, 5.5), 'ok');
  assert.equal(S.levelOf(ph, 7.0), 'ok');
  assert.equal(S.levelOf(ph, 5.4), 'low');
  assert.equal(S.levelOf(ph, 7.1), 'high');
  assert.equal(S.levelOf(ph, undefined), null);
  assert.equal(S.levelOf(ph, NaN), null);
});

test('semua normal: tidak ada notifikasi', () => {
  const { events } = S.sensorTransitions(null, ok, T0);
  assert.deepEqual(events, []);
});

test('keluar batas lalu kembali normal: dua notifikasi, jeda 5 menit', () => {
  const r1 = S.sensorTransitions({}, { ...ok, ph: 4.8 }, T0);
  assert.deepEqual(r1.events.map((e) => [e.key, e.level, e.from]), [['ph', 'low', 'ok']]);
  // Bacaan berikutnya masih rendah: tidak dikirim lagi.
  assert.equal(S.sensorTransitions(r1.next, { ...ok, ph: 4.9 }, T0 + 60_000).events.length, 0);
  // Kembali normal sebelum jeda habis: ditahan, status tetap 'low'.
  const early = S.sensorTransitions(r1.next, ok, T0 + 2 * 60_000);
  assert.equal(early.events.length, 0);
  assert.equal(early.next.ph.level, 'low');
  // Setelah jeda: "kembali Optimal" dikirim.
  const later = S.sensorTransitions(early.next, ok, T0 + S.COOLDOWN_MS);
  assert.deepEqual(later.events.map((e) => [e.key, e.level, e.from]), [['ph', 'ok', 'low']]);
});

test('sensor yang tidak dikirim alat (mis. hum) dilewati, status lama dipertahankan', () => {
  const prev = { hum: { level: 'high', at: T0 } };
  const { events, next } = S.sensorTransitions(prev, { temp: 28, ph: 6, soil: 60 }, T0 + S.COOLDOWN_MS);
  assert.equal(events.length, 0);
  assert.deepEqual(next.hum, prev.hum);
});

test('teks notifikasi sama dengan aplikasi (Indonesia & English)', () => {
  assert.deepEqual(S.sensorMessage({ key: 'ph', level: 'low', value: 4.84 }, 'id'), { title: 'pH tanah 4,8, di bawah', body: 'batas ideal 5,5–7,0' });
  assert.deepEqual(S.sensorMessage({ key: 'temp', level: 'high', value: 35.4 }, 'en'), { title: 'Air temperature 35 °C, above', body: 'the ideal range 24–32 °C' });
  assert.deepEqual(S.sensorMessage({ key: 'soil', level: 'ok', value: 61 }, 'id'), { title: 'Kelembapan tanah 61 % kembali', body: 'Optimal' });
  assert.equal(S.deviceMessage(false, 'id').title, 'Perangkat IoT terputus');
  assert.equal(S.deviceMessage(true, 'en').title, 'IoT device reconnected');
});

test('status alat: detik atau milidetik, status.online=false, dan belum pernah mengirim data', () => {
  const now = T0;
  assert.equal(S.isOnline({ ts: (now - 30_000) / 1000 }, null, now), true);
  assert.equal(S.isOnline({ ts: now - S.OFFLINE_MS - 1 }, null, now), false);
  assert.equal(S.isOnline({ ts: now - 10 * 60_000 }, { lastSeen: now - 5_000 }, now), true);
  assert.equal(S.isOnline({ ts: now }, { online: false }, now), false);
  assert.equal(S.isOnline(null, null, now), null);
});

test('token: preferensi sensor, sensor aktif, perangkat, dan bahasa', () => {
  const all = {
    u1: { a: { token: 't1', lang: 'en', sensor: true, sensors: 'temp,ph', device: 'agrolens-01' } },
    u2: { b: { token: 't2', lang: 'id', sensor: false, sensors: 'temp,ph,soil,hum' } },
    u3: { c: { token: 't3', sensors: 'soil' }, d: { token: '' } },
    u4: { e: { token: 't4', device: 'lain' } },
  };
  assert.deepEqual(S.pickTokens(all, 'agrolens-01', 'sensor', 'ph').map((t) => [t.token, t.lang]), [['t1', 'en']]);
  assert.deepEqual(S.pickTokens(all, 'agrolens-01', 'sensor', 'soil').map((t) => t.token), ['t3']);
  // Status alat dikirim ke semua token perangkat itu, tanpa melihat preferensi sensor.
  assert.deepEqual(S.pickTokens(all, 'agrolens-01', 'device').map((t) => t.token), ['t1', 't2', 't3']);
});

test('pesan FCM memakai tag yang sama dengan notifikasi aplikasi', () => {
  const m = S.fcmMessage(['t1'], { title: 'A', body: 'B' }, 'sensor_ph', 'monitor');
  assert.equal(m.android.notification.tag, 'sensor_ph');
  assert.equal(m.android.notification.channelId, 'alerts');
  assert.deepEqual(m.data, { action: 'monitor' });
  assert.equal(S.isDeadToken('messaging/registration-token-not-registered'), true);
  assert.equal(S.isDeadToken('messaging/internal-error'), false);
});
