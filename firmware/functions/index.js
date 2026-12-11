// Cloud Functions AgroLens: pemulihan kata sandi dengan kode verifikasi 6 digit lewat email
// (SRS FR-05, FR-06, FR-07, FR-08, NFR-11).
//
// Satu endpoint HTTPS: POST https://asia-southeast2-<project-id>.cloudfunctions.net/passwordReset
//   {"action":"request","email":"..."}                         -> kirim kode ke email
//   {"action":"verify","email":"...","code":"123456"}          -> {"token":"..."} bila kode benar
//   {"action":"reset","email":"...","token":"...","password":"..."} -> ganti kata sandi
//
// Kode disimpan sebagai hash di Realtime Database `passwordResets/<sha256(email)>` (tidak bisa dibaca
// aplikasi; lihat database.rules.json). Kode berlaku 10 menit, sekali pakai, maks. 5 kali salah,
// kirim ulang setelah 60 detik, paling banyak 5 kode per email dalam 24 jam. Catatan dibaca dan ditulis lewat
// transaksi agar permintaan yang datang bersamaan tidak bisa melewati batas-batas itu.
'use strict';
const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');
const nodemailer = require('nodemailer');
const L = require('./reset_logic');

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
        // Transaksi: permintaan yang datang bersamaan tidak bisa melewati jeda 60 detik atau batas harian.
        // `out` berasal dari pemanggilan terakhir, yaitu yang benar-benar tersimpan.
        let out;
        const tx = await ref.transaction((cur) => {
          out = L.issueCode(cur, now);
          return out.error ? cur : out.record;
        });
        if (!tx.committed) return fail(res, 500, 'server');
        if (out.error) return fail(res, 429, out.error, { retryAfter: out.retryAfter });
        try {
          await sendCodeEmail(email, out.code);
        } catch (e) {
          console.error('Gagal mengirim email kode', e);
          await ref.set(L.sendFailed(out.record)); // kode dibuang, hitungan harian tetap
          return fail(res, 502, 'send_failed');
        }
        return reply(res, 200, { ok: true, message: 'Kode verifikasi dikirim ke email Anda.', retryAfter: Math.round(L.RESEND_COOLDOWN_MS / 1000), expiresIn: Math.round(L.CODE_TTL_MS / 1000) });
      }
      if (action === 'verify') {
        // Transaksi: hitungan percobaan dan tanda "sudah dipakai" diperbarui secara atomik. Dulu catatan dibaca lalu
        // ditulis terpisah, sehingga banyak permintaan sekaligus semuanya melihat attempts = 0 dan bisa menebak kode
        // jauh lebih dari 5 kali.
        const code = String(body.code || '');
        let out;
        const tx = await ref.transaction((cur) => {
          out = L.checkCode(cur, code, now);
          return out.record || cur;
        });
        if (!tx.committed) return fail(res, 500, 'server');
        if (!out.ok) return fail(res, 400, out.error, out.remaining === undefined ? {} : { remaining: out.remaining });
        return reply(res, 200, { ok: true, token: out.token, message: 'Kode terverifikasi.' });
      }
      if (action === 'reset') {
        // Syarat kata sandi diperiksa dulu agar token tidak terpakai oleh kata sandi yang ditolak.
        const policy = L.passwordPolicyError(body.password);
        if (policy) return fail(res, 400, 'weak_password', { message: policy });
        // Token dipakai secara atomik: dari dua permintaan bersamaan hanya satu yang lolos.
        let tok;
        const tx = await ref.transaction((cur) => {
          tok = L.consumeToken(cur, body.token, now);
          return tok.ok ? tok.record : cur;
        });
        if (!tx.committed) return fail(res, 500, 'server');
        if (!tok.ok) return fail(res, 400, tok.error);
        const user = await admin.auth().getUserByEmail(email);
        await admin.auth().updateUser(user.uid, { password: String(body.password) });
        await admin.auth().revokeRefreshTokens(user.uid); // sesi lama di perangkat lain ikut keluar
        return reply(res, 200, { ok: true, message: 'Kata sandi berhasil diubah. Silakan masuk.' });
      }
      return fail(res, 400, 'bad_request');
    } catch (e) {
      console.error('passwordReset error', e);
      return fail(res, 500, 'server');
    }
  },
);
