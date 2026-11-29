// Cloud Functions AgroLens:
// 1. passwordReset: pemulihan kata sandi dengan kode verifikasi 6 digit lewat email
//    (SRS FR-05, FR-06, FR-07, FR-08, NFR-11).
// 2. sensorAlert + deviceWatch: push notification (FCM) peringatan sensor dan status alat IoT,
//    tetap sampai walaupun aplikasi ditutup (lihat bagian bawah file).
//
// Satu endpoint HTTPS: POST https://asia-southeast2-<project-id>.cloudfunctions.net/passwordReset
//   {"action":"request","email":"..."}                         -> kirim kode ke email
//   {"action":"verify","email":"...","code":"123456"}          -> {"token":"..."} bila kode benar
//   {"action":"reset","email":"...","token":"...","password":"..."} -> ganti kata sandi
//
// Kode disimpan sebagai hash di Realtime Database `passwordResets/<sha256(email)>` (tidak bisa dibaca
// aplikasi; lihat database.rules.json). Kode berlaku 10 menit, sekali pakai, maks. 5 kali salah,
// kirim ulang setelah 60 detik.
'use strict';
const { onRequest } = require('firebase-functions/v2/https');
const { onValueWritten } = require('firebase-functions/v2/database');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');
const nodemailer = require('nodemailer');
const L = require('./reset_logic');
const S = require('./sensor_logic');

admin.initializeApp();

const SMTP_USER = defineSecret('SMTP_USER'); // mis. akun Gmail pengirim
const SMTP_PASS = defineSecret('SMTP_PASS'); // App Password Gmail (bukan kata sandi akun)

function reply(res, status, body) {
  res.status(status).json(body);
}

function fail(res, status, error, extra = {}) {
  reply(res, status, { ok: false, error, message: L.MESSAGES[error] || L.MESSAGES.server, ...extra });
}

async function sendCodeEmail(to, code) {
  const transport = nodemailer.createTransport({
    service: 'gmail',
    auth: { user: SMTP_USER.value(), pass: SMTP_PASS.value() },
  });
  const minutes = Math.round(L.CODE_TTL_MS / 60000);
  await transport.sendMail({
    from: `AgroLens <${SMTP_USER.value()}>`,
    to,
    subject: `Kode verifikasi AgroLens: ${code}`,
    text: `Kode verifikasi pemulihan kata sandi AgroLens Anda: ${code}\n\n` +
      `Kode berlaku ${minutes} menit dan hanya dapat digunakan satu kali.\n` +
      'Abaikan email ini bila Anda tidak meminta pemulihan kata sandi.',
  });
}

exports.passwordReset = onRequest(
  { region: 'asia-southeast2', secrets: [SMTP_USER, SMTP_PASS], maxInstances: 5 },
  async (req, res) => {
    if (req.method !== 'POST') return fail(res, 405, 'bad_request');
    const body = (req.body && typeof req.body === 'object') ? req.body : {};
    const action = String(body.action || '');
    const email = L.normEmail(body.email);
    if (!L.isEmail(email)) return fail(res, 400, 'invalid_email');
    const ref = admin.database().ref(`passwordResets/${L.emailKey(email)}`);
    const now = Date.now();
    try {
      if (action === 'request') {
        let user;
        try {
          user = await admin.auth().getUserByEmail(email);
        } catch (e) {
          if (e && e.code === 'auth/user-not-found') return fail(res, 404, 'not_found');
          throw e;
        }
        if (!user.providerData.some((p) => p.providerId === 'password')) return fail(res, 409, 'google_account');
        const prev = (await ref.get()).val();
        const out = L.issueCode(prev, now);
        if (out.error) return fail(res, 429, out.error, { retryAfter: out.retryAfter });
        await ref.set(out.record);
        try {
          await sendCodeEmail(email, out.code);
        } catch (e) {
          console.error('Gagal mengirim email kode', e);
          await ref.remove();
          return fail(res, 502, 'send_failed');
        }
        return reply(res, 200, { ok: true, message: 'Kode verifikasi dikirim ke email Anda.', retryAfter: Math.round(L.RESEND_COOLDOWN_MS / 1000), expiresIn: Math.round(L.CODE_TTL_MS / 1000) });
      }
      if (action === 'verify') {
        const rec = (await ref.get()).val();
        const out = L.checkCode(rec, String(body.code || ''), now);
        if (out.record) await ref.set(out.record);
        if (!out.ok) return fail(res, 400, out.error, out.remaining === undefined ? {} : { remaining: out.remaining });
        return reply(res, 200, { ok: true, token: out.token, message: 'Kode terverifikasi.' });
      }
      if (action === 'reset') {
        const rec = (await ref.get()).val();
        const tok = L.checkToken(rec, body.token, now);
        if (!tok.ok) return fail(res, 400, tok.error);
        const policy = L.passwordPolicyError(body.password);
        if (policy) return fail(res, 400, 'weak_password', { message: policy });
        const user = await admin.auth().getUserByEmail(email);
        await admin.auth().updateUser(user.uid, { password: String(body.password) });
        await admin.auth().revokeRefreshTokens(user.uid); // sesi lama di perangkat lain ikut keluar
        await ref.remove(); // token sekali pakai
        return reply(res, 200, { ok: true, message: 'Kata sandi berhasil diubah. Silakan masuk.' });
      }
      return fail(res, 400, 'bad_request');
    } catch (e) {
      console.error('passwordReset error', e);
      return fail(res, 500, 'server');
    }
  },
);

// ---------------------------------------------------------------------------------------------
// Push notification sensor & alat IoT (FCM)
//
// Token HP disimpan aplikasi di pushTokens/{uid}/{key} = {token, lang, sensor, sensors, device}
// (lib/push_service.dart). Status yang sudah diberitahukan disimpan di pushState/{deviceId}
// (tidak bisa dibaca aplikasi; lihat database.rules.json) supaya notifikasi hanya dikirim saat
// status berubah, bukan setiap 20 detik saat ESP32 mengirim data.
//
// Fungsi harus berada di lokasi yang sama dengan Realtime Database (databaseURL ...asia-southeast1).
const DB_REGION = 'asia-southeast1';

/** Kirim ke token sesuai bahasanya; token yang sudah tidak berlaku dihapus. */
async function sendTo(targets, messageFor, tag, action) {
  const byLang = {};
  for (const t of targets) (byLang[t.lang] = byLang[t.lang] || []).push(t);
  const dead = [];
  for (const [lang, list] of Object.entries(byLang)) {
    for (let i = 0; i < list.length; i += 500) {
      const chunk = list.slice(i, i + 500);
      const res = await admin.messaging().sendEachForMulticast(S.fcmMessage(chunk.map((t) => t.token), messageFor(lang), tag, action));
      res.responses.forEach((r, j) => {
        if (!r.success && r.error && S.isDeadToken(r.error.code)) dead.push(chunk[j]);
      });
    }
  }
  await Promise.all(dead.map((t) => admin.database().ref(`pushTokens/${t.uid}/${t.key}`).remove()));
}

async function allTokens() {
  return (await admin.database().ref('pushTokens').get()).val() || {};
}

// ESP32 menulis devices/{deviceId}/latest (tiap 20 detik): cek batas ideal tiap sensor.
exports.sensorAlert = onValueWritten(
  { ref: '/devices/{deviceId}/latest', region: DB_REGION, maxInstances: 3 },
  async (event) => {
    const reading = event.data.after.val();
    if (!reading || typeof reading !== 'object') return;
    const deviceId = event.params.deviceId;
    const now = Date.now();
    let events = [];
    let cameOnline = false;
    // Transaksi: dua pemanggilan yang berdekatan tidak mengirim notifikasi yang sama dua kali.
    await admin.database().ref(`pushState/${deviceId}`).transaction((cur) => {
      const st = cur || {};
      const r = S.sensorTransitions(st.sensors, reading, now);
      events = r.events;
      cameOnline = st.online === false;
      if (!events.length && !cameOnline && st.online === true) return undefined; // tidak ada perubahan
      return { ...st, sensors: r.next, online: true, onlineAt: cameOnline || !st.onlineAt ? now : st.onlineAt };
    });
    if (!events.length && !cameOnline) return;
    const tokens = await allTokens();
    if (cameOnline) {
      await sendTo(S.pickTokens(tokens, deviceId, 'device'), (lang) => S.deviceMessage(true, lang), 'device', 'devices');
    }
    for (const ev of events) {
      await sendTo(S.pickTokens(tokens, deviceId, 'sensor', ev.key), (lang) => S.sensorMessage(ev, lang), `sensor_${ev.key}`, 'monitor');
    }
  },
);

// Alat berhenti mengirim data tidak memicu penulisan apa pun, jadi dicek berkala.
exports.deviceWatch = onSchedule(
  { schedule: 'every 5 minutes', region: DB_REGION, timeZone: 'Asia/Jakarta' },
  async () => {
    const tokens = await allTokens();
    const ids = new Set();
    for (const entries of Object.values(tokens)) {
      for (const e of Object.values(entries || {})) if (e && e.token) ids.add(e.device || 'agrolens-01');
    }
    const now = Date.now();
    for (const deviceId of ids) {
      const db = admin.database();
      const [latest, status] = await Promise.all([db.ref(`devices/${deviceId}/latest`).get(), db.ref(`devices/${deviceId}/status`).get()]);
      if (S.isOnline(latest.val(), status.val(), now) !== false) continue;
      let wentOffline = false;
      await db.ref(`pushState/${deviceId}`).transaction((cur) => {
        const st = cur || {};
        wentOffline = st.online !== false;
        if (!wentOffline) return undefined;
        return { ...st, online: false, offlineAt: now };
      });
      if (wentOffline) {
        await sendTo(S.pickTokens(tokens, deviceId, 'device'), (lang) => S.deviceMessage(false, lang), 'device', 'devices');
      }
    }
  },
);
