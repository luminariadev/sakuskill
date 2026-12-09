/**
 * Pengirim email kode verifikasi.
 *
 * Tanpa layanan berbayar / pihak ketiga:
 * - SMTP_HOST kosong  → mode pengembangan: kode dicetak ke log server
 *   (hanya bila NODE_ENV !== 'production').
 * - SMTP_HOST terisi  → kirim lewat SMTP apa pun yang Anda punya (mis. SMTP
 *   kampus, Gmail App Password). Perlu paket `nodemailer`
 *   (`npm i nodemailer` di folder backend); sengaja tidak jadi dependensi
 *   wajib agar build tetap ringan.
 *
 * Env: SMTP_HOST, SMTP_PORT, SMTP_SECURE, SMTP_USER, SMTP_PASS, EMAIL_FROM.
 */
const env = require('../config/env');

function smtpConfigured() {
  return Boolean(process.env.SMTP_HOST);
}

/** Verifikasi email hanya aktif bila diminta DAN ada cara mengirim kodenya. */
function verificationEnabled() {
  if (String(process.env.EMAIL_VERIFICATION_ENABLED || '').toLowerCase() !== 'true') {
    return false;
  }
  return smtpConfigured() || env.nodeEnv !== 'production';
}

async function sendVerificationCode(email, kode) {
  if (!smtpConfigured()) {
    // Mode pengembangan lokal (verificationEnabled() menjamin bukan production).
    console.log(`[DEV] kode verifikasi ${email}: ${kode}`);
    return { delivered: false, mode: 'log' };
  }

  let nodemailer;
  try {
    // eslint-disable-next-line global-require, import/no-unresolved
    nodemailer = require('nodemailer');
  } catch (_) {
    console.error('[MAILER] SMTP_HOST diisi tetapi paket "nodemailer" belum terpasang.');
    return { delivered: false, mode: 'missing-nodemailer' };
  }

  const transport = nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port: parseInt(process.env.SMTP_PORT || '587', 10),
    secure: String(process.env.SMTP_SECURE || '').toLowerCase() === 'true',
    auth: process.env.SMTP_USER
      ? { user: process.env.SMTP_USER, pass: process.env.SMTP_PASS || '' }
      : undefined,
  });
  await transport.sendMail({
    from: process.env.EMAIL_FROM || process.env.SMTP_USER || 'no-reply@sakuskill.local',
    to: email,
    subject: `Kode verifikasi SakuSkill: ${kode}`,
    text:
      `Kode verifikasi SakuSkill Anda: ${kode}\n\n` +
      'Kode berlaku 10 menit. Abaikan email ini bila Anda tidak mendaftar.',
  });
  return { delivered: true, mode: 'smtp' };
}

module.exports = { sendVerificationCode, verificationEnabled, smtpConfigured };
