// Logika pemulihan kata sandi AgroLens (FR-05 s.d. FR-08, NFR-11) TANPA ketergantungan Firebase,
// agar bisa diuji langsung dengan `node --test`. index.js memakai fungsi-fungsi ini.
'use strict';
const crypto = require('node:crypto');

const CODE_TTL_MS = 10 * 60 * 1000; // kode berlaku 10 menit
const RESEND_COOLDOWN_MS = 60 * 1000; // jeda kirim ulang 60 detik
const MAX_ATTEMPTS = 5; // kode salah maksimal 5x, setelah itu harus minta kode baru
const TOKEN_TTL_MS = 10 * 60 * 1000; // waktu membuat kata sandi baru setelah kode benar
// Batas kode per email dalam 24 jam. Tanpa batas ini, kode baru tiap 60 detik x 5 tebakan = ±7.200 tebakan per
// hari untuk kode 6 digit, dan kotak masuk korban dibanjiri email kode.
const MAX_CODES_PER_DAY = 5;
const DAY_MS = 24 * 60 * 60 * 1000;

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

function normEmail(e) {
  return String(e || '').trim().toLowerCase();
}

function isEmail(e) {
  return EMAIL_RE.test(normEmail(e));
}

/** Kunci node database: hash email (email tidak dipakai mentah sebagai path). */
function emailKey(email) {
  return crypto.createHash('sha256').update(normEmail(email)).digest('hex');
}

function genCode() {
  return String(crypto.randomInt(0, 1000000)).padStart(6, '0');
}

function hashSecret(secret, salt) {
  return crypto.createHash('sha256').update(`${salt}:${secret}`).digest('hex');
}

function sameHash(a, b) {
  const x = Buffer.from(String(a), 'hex');
  const y = Buffer.from(String(b), 'hex');
  return x.length === y.length && x.length > 0 && crypto.timingSafeEqual(x, y);
}

/** Sama dengan lib/password_policy.dart (FR-07): minimal 8 karakter, ada angka DAN simbol. */
function passwordPolicyError(pw) {
  const p = String(pw || '');
  if (p.length < 8) return 'Kata sandi minimal 8 karakter.';
  if (p.length > 128) return 'Kata sandi maksimal 128 karakter.';
  if (!/\d/.test(p) || !/[^A-Za-z0-9]/.test(p)) return 'Kata sandi harus mengandung angka dan simbol.';
  return null;
}

/**
 * Membuat kode baru. [prev] = catatan lama (boleh null).
 * Hasil: {error:'cooldown'|'daily_limit', retryAfter} atau {code, record}.
 * Jendela 24 jam (windowStart, sentCount) dibawa ke catatan baru, jadi tidak ter-reset oleh kode baru.
 */
function issueCode(prev, now) {
  if (prev && typeof prev.lastSentAt === 'number' && now - prev.lastSentAt < RESEND_COOLDOWN_MS) {
    return { error: 'cooldown', retryAfter: Math.ceil((RESEND_COOLDOWN_MS - (now - prev.lastSentAt)) / 1000) };
  }
  const inWindow = prev && typeof prev.windowStart === 'number' && now - prev.windowStart < DAY_MS;
  const windowStart = inWindow ? prev.windowStart : now;
  const sent = inWindow ? (prev.sentCount || 0) : 0;
  if (sent >= MAX_CODES_PER_DAY) {
    return { error: 'daily_limit', retryAfter: Math.ceil((windowStart + DAY_MS - now) / 1000) };
  }
  const code = genCode();
  const salt = crypto.randomBytes(16).toString('hex');
  return {
    code,
    record: {
      codeHash: hashSecret(code, salt), salt, expiresAt: now + CODE_TTL_MS, attempts: 0, lastSentAt: now, used: false,
      windowStart, sentCount: sent + 1,
    },
  };
}

/** Catatan setelah email kode gagal terkirim: kode dibuang dan boleh langsung kirim ulang, hitungan harian tetap. */
function sendFailed(rec) {
  if (!rec) return null;
  return { windowStart: rec.windowStart, sentCount: rec.sentCount, lastSentAt: 0 };
}

/**
 * Memeriksa kode. Hasil: {ok:true, token, record} atau {ok:false, error, record?, remaining?}.
 * Kode hanya bisa dipakai SEKALI (used=true setelah benar) dan kedaluwarsa setelah CODE_TTL_MS.
 */
function checkCode(rec, code, now) {
  if (!rec || !rec.codeHash) return { ok: false, error: 'no_request' };
  if (rec.used) return { ok: false, error: 'used' };
  if (now > rec.expiresAt) return { ok: false, error: 'expired' };
  if ((rec.attempts || 0) >= MAX_ATTEMPTS) return { ok: false, error: 'too_many' };
  if (!/^\d{6}$/.test(String(code || ''))) return { ok: false, error: 'format' };
  if (!sameHash(hashSecret(code, rec.salt), rec.codeHash)) {
    const attempts = (rec.attempts || 0) + 1;
    return { ok: false, error: attempts >= MAX_ATTEMPTS ? 'too_many' : 'wrong', remaining: Math.max(0, MAX_ATTEMPTS - attempts), record: { ...rec, attempts } };
  }
  const token = crypto.randomBytes(32).toString('hex');
  return { ok: true, token, record: { ...rec, used: true, tokenHash: hashSecret(token, rec.salt), tokenExpiresAt: now + TOKEN_TTL_MS } };
}

/** Memeriksa token sesi ganti kata sandi (diberikan setelah kode benar). */
function checkToken(rec, token, now) {
  if (!rec || !rec.used || !rec.tokenHash) return { ok: false, error: 'invalid_token' };
  if (now > rec.tokenExpiresAt) return { ok: false, error: 'token_expired' };
  if (!sameHash(hashSecret(String(token || ''), rec.salt), rec.tokenHash)) return { ok: false, error: 'invalid_token' };
  return { ok: true };
}

/**
 * Memakai token (sekali pakai). Hasil: {ok:true, record} dengan token dihapus dari catatan, atau {ok:false, error}.
 * Hitungan harian dipertahankan agar mengganti kata sandi tidak membuka kuota kode baru.
 */
function consumeToken(rec, token, now) {
  const tok = checkToken(rec, token, now);
  if (!tok.ok) return tok;
  return { ok: true, record: { windowStart: rec.windowStart, sentCount: rec.sentCount, lastSentAt: rec.lastSentAt } };
}

/** Pesan Bahasa Indonesia untuk setiap kode error (FR-08). */
const MESSAGES = {
  invalid_email: 'Format email tidak valid.',
  not_found: 'Email belum terdaftar.',
  google_account: 'Akun ini terdaftar dengan Google. Silakan masuk memakai tombol "Masuk dengan Google".',
  cooldown: 'Kode baru dapat dikirim ulang setelah jeda waktu berakhir.',
  daily_limit: 'Batas permintaan kode hari ini sudah tercapai. Coba lagi besok.',
  no_request: 'Belum ada permintaan kode untuk email ini. Kirim kode verifikasi terlebih dahulu.',
  used: 'Kode ini sudah digunakan. Minta kode baru.',
  expired: 'Kode sudah kedaluwarsa. Minta kode baru.',
  too_many: 'Terlalu banyak percobaan kode salah. Minta kode baru.',
  format: 'Masukkan 6 digit kode.',
  wrong: 'Kode salah, coba lagi.',
  invalid_token: 'Sesi pemulihan tidak valid. Ulangi dari awal.',
  token_expired: 'Sesi pemulihan sudah berakhir. Ulangi dari awal.',
  weak_password: 'Kata sandi belum memenuhi syarat.',
  send_failed: 'Email kode verifikasi gagal dikirim. Coba lagi beberapa saat lagi.',
  bad_request: 'Permintaan tidak valid.',
  server: 'Terjadi kesalahan pada server. Coba lagi.',
};

module.exports = {
  CODE_TTL_MS, RESEND_COOLDOWN_MS, MAX_ATTEMPTS, TOKEN_TTL_MS, MAX_CODES_PER_DAY, DAY_MS, MESSAGES,
  normEmail, isEmail, emailKey, genCode, hashSecret, passwordPolicyError, issueCode, sendFailed, checkCode, checkToken,
  consumeToken,
};
