// Uji logika pemulihan kata sandi (FR-05 s.d. FR-08, NFR-11). Jalankan: npm test
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../reset_logic');

const T0 = 1_800_000_000_000;

test('kode 6 digit, disimpan sebagai hash (bukan teks biasa)', () => {
  const { code, record } = L.issueCode(null, T0);
  assert.match(code, /^\d{6}$/);
  assert.equal(JSON.stringify(record).includes(code), false);
  assert.equal(record.expiresAt, T0 + L.CODE_TTL_MS);
  assert.equal(record.used, false);
});

test('kirim ulang ditolak sebelum jeda 60 detik, diizinkan sesudahnya', () => {
  const first = L.issueCode(null, T0);
  const early = L.issueCode(first.record, T0 + 30_000);
  assert.equal(early.error, 'cooldown');
  assert.equal(early.retryAfter, 30);
  const later = L.issueCode(first.record, T0 + 60_000);
  assert.ok(later.code);
  assert.notEqual(later.record.codeHash, first.record.codeHash);
});

test('kode benar -> token; kode hanya bisa dipakai sekali', () => {
  const { code, record } = L.issueCode(null, T0);
  const ok = L.checkCode(record, code, T0 + 1000);
  assert.equal(ok.ok, true);
  assert.match(ok.token, /^[0-9a-f]{64}$/);
  const again = L.checkCode(ok.record, code, T0 + 2000);
  assert.deepEqual([again.ok, again.error], [false, 'used']);
});

test('kode salah dihitung, setelah 5x harus minta kode baru', () => {
  const { code, record } = L.issueCode(null, T0);
  const wrongCode = code === '000000' ? '111111' : '000000';
  let rec = record;
  for (let i = 1; i <= 4; i++) {
    const r = L.checkCode(rec, wrongCode, T0);
    assert.equal(r.error, 'wrong');
    assert.equal(r.remaining, 5 - i);
    rec = r.record;
  }
  const fifth = L.checkCode(rec, wrongCode, T0);
  assert.equal(fifth.error, 'too_many');
  assert.equal(L.checkCode(fifth.record, code, T0).error, 'too_many'); // kode benar pun ditolak
});

test('kode kedaluwarsa ditolak', () => {
  const { code, record } = L.issueCode(null, T0);
  assert.equal(L.checkCode(record, code, T0 + L.CODE_TTL_MS + 1).error, 'expired');
});

test('format kode dan permintaan yang tidak ada', () => {
  const { record } = L.issueCode(null, T0);
  assert.equal(L.checkCode(record, '12ab', T0).error, 'format');
  assert.equal(L.checkCode(null, '123456', T0).error, 'no_request');
});

test('token: benar, salah, kedaluwarsa', () => {
  const { code, record } = L.issueCode(null, T0);
  const v = L.checkCode(record, code, T0);
  assert.equal(L.checkToken(v.record, v.token, T0 + 1000).ok, true);
  assert.equal(L.checkToken(v.record, 'ab'.repeat(32), T0 + 1000).error, 'invalid_token');
  assert.equal(L.checkToken(v.record, v.token, T0 + L.TOKEN_TTL_MS + 1).error, 'token_expired');
  assert.equal(L.checkToken(record, v.token, T0).error, 'invalid_token'); // belum diverifikasi
});

test('syarat kata sandi FR-07 sama dengan aplikasi', () => {
  assert.equal(L.passwordPolicyError('Padi2026!'), null);
  assert.equal(L.passwordPolicyError('Pa1!'), 'Kata sandi minimal 8 karakter.');
  assert.equal(L.passwordPolicyError('padisawah'), 'Kata sandi harus mengandung angka dan simbol.');
  assert.equal(L.passwordPolicyError('padisawah1'), 'Kata sandi harus mengandung angka dan simbol.');
  assert.equal(L.passwordPolicyError('padi!sawah'), 'Kata sandi harus mengandung angka dan simbol.');
});

test('email dinormalisasi dan divalidasi; kunci database = hash', () => {
  assert.equal(L.normEmail('  Petani@Mail.COM '), 'petani@mail.com');
  assert.equal(L.isEmail('petani@mail.com'), true);
  assert.equal(L.isEmail('petani@mail'), false);
  assert.equal(L.emailKey('Petani@mail.com'), L.emailKey('petani@mail.com'));
  assert.match(L.emailKey('petani@mail.com'), /^[0-9a-f]{64}$/);
});

test('semua kode error punya pesan Bahasa Indonesia', () => {
  for (const k of ['not_found', 'cooldown', 'used', 'expired', 'too_many', 'format', 'wrong', 'invalid_token', 'token_expired', 'weak_password', 'send_failed', 'google_account']) {
    assert.ok(L.MESSAGES[k] && L.MESSAGES[k].length > 5, k);
  }
});

test('batas harian: paling banyak 5 kode per email dalam 24 jam, jendela tidak ter-reset oleh kode baru', () => {
  let rec = null;
  for (let i = 0; i < L.MAX_CODES_PER_DAY; i++) {
    const out = L.issueCode(rec, T0 + i * 61_000);
    assert.ok(out.code, `kode ke-${i + 1}`);
    assert.equal(out.record.sentCount, i + 1);
    assert.equal(out.record.windowStart, T0);
    rec = out.record;
  }
  const sixth = L.issueCode(rec, T0 + 10 * 61_000);
  assert.equal(sixth.error, 'daily_limit');
  assert.equal(sixth.retryAfter, Math.ceil((L.DAY_MS - 10 * 61_000) / 1000));
  // setelah 24 jam jendela baru dimulai
  const next = L.issueCode(rec, T0 + L.DAY_MS);
  assert.ok(next.code);
  assert.deepEqual([next.record.windowStart, next.record.sentCount], [T0 + L.DAY_MS, 1]);
});

test('kode salah 5x lalu minta kode baru tetap dihitung dalam batas harian', () => {
  const first = L.issueCode(null, T0);
  const wrongCode = '000000' === first.code ? '111111' : '000000';
  let rec = first.record;
  for (let i = 0; i < L.MAX_ATTEMPTS; i++) rec = L.checkCode(rec, wrongCode, T0).record;
  const again = L.issueCode(rec, T0 + 61_000);
  assert.equal(again.record.sentCount, 2);
  assert.equal(again.record.windowStart, T0);
});

test('email gagal terkirim: kode dibuang, boleh kirim ulang segera, hitungan harian tetap', () => {
  const out = L.issueCode(null, T0);
  const rec = L.sendFailed(out.record);
  assert.equal(L.checkCode(rec, out.code, T0).error, 'no_request');
  const retry = L.issueCode(rec, T0 + 1000);
  assert.ok(retry.code);
  assert.equal(retry.record.sentCount, 2);
});

test('token hanya bisa dipakai sekali; jeda dan batas harian tetap berlaku sesudahnya', () => {
  const { code, record } = L.issueCode(null, T0);
  const v = L.checkCode(record, code, T0);
  const used = L.consumeToken(v.record, v.token, T0 + 1000);
  assert.equal(used.ok, true);
  assert.equal(L.consumeToken(used.record, v.token, T0 + 2000).error, 'invalid_token');
  assert.equal(L.issueCode(used.record, T0 + 2000).error, 'cooldown');
  assert.equal(L.issueCode(used.record, T0 + 61_000).record.sentCount, 2);
  assert.equal(L.consumeToken(v.record, 'ab'.repeat(32), T0).error, 'invalid_token');
});

test('setiap kode error punya pesan', () => {
  for (const e of ['daily_limit', 'cooldown', 'too_many', 'invalid_token']) assert.ok(L.MESSAGES[e], e);
});
