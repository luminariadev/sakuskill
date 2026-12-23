/**
 * Uji verifikasi email dengan kode 6 digit (docs/KONTRAK_VERIFIKASI_EMAIL.md).
 * Kode dibaca dari log mode pengembangan ("[DEV] kode verifikasi ...").
 *
 *   npm run test:email
 */
process.env.EMAIL_VERIFICATION_ENABLED = 'true';
delete process.env.SMTP_HOST;

const app = require('../app');
const db = require('../config/database');

function assert(cond, message) {
  if (!cond) throw new Error('GAGAL: ' + message);
  console.log('  ✓ ' + message);
}

// Tangkap kode yang dicetak mailer mode pengembangan.
const codes = {};
const originalLog = console.log;
console.log = (...args) => {
  const line = args.join(' ');
  const m = line.match(/^\[DEV\] kode verifikasi (\S+): (\d{6})$/);
  if (m) codes[m[1]] = m[2];
  else originalLog(...args);
};

async function run() {
  const server = app.listen(0);
  const baseUrl = 'http://localhost:' + server.address().port + '/api/v1';
  const request = async (method, path, { token, body } = {}) => {
    const headers = { 'Content-Type': 'application/json' };
    if (token) headers.Authorization = 'Bearer ' + token;
    const res = await fetch(baseUrl + path, {
      method,
      headers,
      body: body ? JSON.stringify(body) : undefined,
    });
    return { status: res.status, body: await res.json() };
  };

  try {
    originalLog('=== UJI VERIFIKASI EMAIL (KODE 6 DIGIT) ===');
    const ts = Date.now();
    const email = `verif.${ts}@example.com`;
    const password = 'PasswordAman123!';

    const reg = await request('POST', '/auth/register', {
      body: { nama: 'Penguji Verifikasi', email, kata_sandi: password },
    });
    assert(reg.status === 201, 'register berhasil (201)');
    assert(reg.body.data.perlu_verifikasi_email === true, 'register meminta verifikasi email');
    assert(!reg.body.data.token, 'register tidak mengirim token');
    assert(reg.body.data.kirim_ulang_dalam_detik === 60, 'jeda kirim ulang 60 detik');
    assert(/^\d{6}$/.test(codes[email] || ''), 'kode 6 digit dikirim (log dev)');

    const early = await request('POST', '/auth/login', { body: { email, kata_sandi: password } });
    assert(
      early.status === 403 && early.body.error.code === 'EMAIL_NOT_VERIFIED',
      'login sebelum verifikasi ditolak (403 EMAIL_NOT_VERIFIED)'
    );

    const badPass = await request('POST', '/auth/login', { body: { email, kata_sandi: 'SalahSalah1' } });
    assert(badPass.status === 401, 'kata sandi salah tetap 401 (tidak bocorkan status email)');

    const tooFast = await request('POST', '/auth/email/resend', { body: { email } });
    assert(
      tooFast.status === 429 && tooFast.body.error.code === 'TERLALU_CEPAT',
      'kirim ulang < 60 detik ditolak (429)'
    );
    assert(
      tooFast.body.error.details[0].kirim_ulang_dalam_detik > 0,
      '429 memuat sisa detik di details[0]'
    );

    const unknown = await request('POST', '/auth/email/resend', {
      body: { email: `tidak.ada.${ts}@example.com` },
    });
    assert(unknown.status === 200, 'resend email tak dikenal tetap 200 (tidak bocorkan akun)');

    const code = codes[email];
    const wrong = code === '000000' ? '000001' : '000000';
    const bad = await request('POST', '/auth/email/verify', { body: { email, kode: wrong } });
    assert(bad.status === 400 && bad.body.error.code === 'KODE_SALAH', 'kode salah ditolak (400)');
    assert(bad.body.error.details[0].sisa_percobaan === 4, 'sisa percobaan 4');

    const shape = await request('POST', '/auth/email/verify', { body: { email, kode: '12ab' } });
    assert(shape.status === 422, 'kode bukan 6 digit ditolak (422)');

    const ok = await request('POST', '/auth/email/verify', { body: { email, kode: code } });
    assert(ok.status === 200 && !!ok.body.data.token, 'kode benar → 200 + token');
    assert(ok.body.data.user.email_terverifikasi === true, 'user ditandai terverifikasi');

    const me = await request('GET', '/orders', { token: ok.body.data.token });
    assert(me.status === 200, 'token hasil verifikasi dapat dipakai');

    const again = await request('POST', '/auth/email/verify', { body: { email, kode: code } });
    assert(
      again.status === 409 && again.body.error.code === 'EMAIL_SUDAH_TERVERIFIKASI',
      'verifikasi ulang → 409'
    );

    const login = await request('POST', '/auth/login', { body: { email, kata_sandi: password } });
    assert(login.status === 200 && !!login.body.data.token, 'login setelah verifikasi berhasil');

    // Dua skenario berikut memanggil service langsung (rate limiter auth HTTP
    // dibatasi 12 request/menit per IP).
    const authService = require('../modules/auth/auth.service');
    const failure = async (promise) => {
      try {
        await promise;
        return null;
      } catch (err) {
        return err;
      }
    };

    // 5 kali salah → kode hangus.
    const email2 = `verif2.${ts}@example.com`;
    await authService.register({ nama: 'Penguji Dua', email: email2, kata_sandi: password, kategori_pengguna: 'Mahasiswa' });
    const real2 = codes[email2];
    const wrong2 = real2 === '000000' ? '000001' : '000000';
    let last;
    for (let i = 0; i < 5; i += 1) {
      last = await failure(authService.verifyEmail({ email: email2, kode: wrong2 }));
    }
    assert(last.details[0].sisa_percobaan === 0, 'percobaan ke-5 → sisa 0');
    const dead = await failure(authService.verifyEmail({ email: email2, kode: real2 }));
    assert(dead && dead.code === 'KODE_KEDALUWARSA', 'kode hangus setelah 5 kali salah (KODE_KEDALUWARSA)');

    // Fitur dimatikan → perilaku lama (token langsung).
    process.env.EMAIL_VERIFICATION_ENABLED = 'false';
    const off = await authService.register({
      nama: 'Tanpa Verifikasi',
      email: `off.${ts}@example.com`,
      kata_sandi: password,
      kategori_pengguna: 'Mahasiswa',
    });
    assert(!!off.token && off.user.email_terverifikasi === true, 'fitur nonaktif → register langsung dapat token');

    originalLog('\n=== SEMUA UJI VERIFIKASI EMAIL LULUS ===');
  } finally {
    server.close();
    await db.pool.end().catch(() => {});
  }
}

run().catch((err) => {
  originalLog(err.message);
  process.exit(1);
});
