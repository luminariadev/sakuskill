/**
 * Verifikasi sinkron aplikasi ↔ web admin untuk jalur komplain & sengketa:
 * order dibayar (escrow) → pelanggan melapor → muncul di /admin/disputes dan
 * /admin/escrow → admin memutus REFUND_100 → dana kembali ke dompet pelanggan,
 * order dibatalkan, dan ledger admin ikut berubah.
 *
 * Akun admin lokal: ADMIN_EMAIL / ADMIN_PASSWORD (bawaan: akun demo di
 * PANDUAN_DEMO_DAN_PRESENTASI.md).
 *
 *   npm run test:dispute
 */
process.env.EMAIL_VERIFICATION_ENABLED = 'false';
const app = require('../app');
const db = require('../config/database');

function assert(cond, message) {
  if (!cond) throw new Error('GAGAL: ' + message);
  console.log('  ✓ ' + message);
}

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
    console.log('=== UJI SINKRON KOMPLAIN & SENGKETA (APLIKASI ↔ ADMIN) ===');
    const ts = Date.now();
    const password = 'PasswordAman123!';
    const reg = (nama, email) =>
      request('POST', '/auth/register', { body: { nama, email, kata_sandi: password } });
    const provider = (await reg('Penyedia Sengketa', `penyedia.sgk.${ts}@example.com`)).body.data;
    const customer = (await reg('Pelanggan Sengketa', `pelanggan.sgk.${ts}@example.com`)).body.data;
    const tp = provider.token;
    const tc = customer.token;

    const admin = await request('POST', '/auth/login', {
      body: {
        email: process.env.ADMIN_EMAIL || 'admin@sakuskill.ac.id',
        kata_sandi: process.env.ADMIN_PASSWORD || 'rahasia123',
      },
    });
    assert(admin.status === 200, 'login admin berhasil');
    const ta = admin.body.data.token;

    const gig = await request('POST', '/gigs', {
      token: tp,
      body: {
        judul: 'Desain Poster Uji Sengketa',
        deskripsi: 'Desain poster acara untuk pengujian alur komplain dan sengketa.',
        skill_id: 1,
        harga: 50000,
        latitude: -6.9315,
        longitude: 107.718,
        tipe_penawaran: 'Berbayar',
        status: 'Aktif',
      },
    });
    const order = await request('POST', '/orders', {
      token: tc,
      body: {
        listing_id: gig.body.data.listing_id,
        ruang_lingkup: 'Poster A3 untuk seminar kampus.',
        catatan_kebutuhan: 'Poster A3 untuk seminar kampus.',
        harga_kesepakatan: 50000,
        tenggat_pekerjaan: new Date(Date.now() + 3 * 86400000).toISOString(),
      },
    });
    const orderId = order.body.data.order_id;
    await request('POST', `/orders/${orderId}/accept`, { token: tp });
    await request('POST', '/payments', { token: tc, body: { order_id: orderId } });
    await request('POST', `/payments/${orderId}/simulate-success`, { token: tc });
    const started = await request('POST', `/orders/${orderId}/start`, { token: tp });
    assert(started.body.data.status_kode === 'in_progress', 'order dibayar dan dikerjakan');

    const escrowBefore = (await request('GET', '/admin/escrow', { token: ta })).body.data;
    const rowBefore = JSON.stringify(escrowBefore).includes(orderId.slice(0, 8).toUpperCase());
    assert(rowBefore, 'order tampil di ledger escrow admin');

    const walletBefore = (await request('GET', '/payments/wallet', { token: tc })).body.data;
    const saldoBefore = Number(walletBefore.saldo_dompet);

    const report = await request('POST', '/reports', {
      token: tc,
      body: {
        target_tipe: 'Pesanan',
        target_id: orderId,
        alasan: 'Hasil tidak sesuai brief',
        keterangan: 'Poster yang dikirim tidak sesuai dengan permintaan awal saya.',
      },
    });
    assert(report.status === 201, 'pelanggan mengajukan komplain dari aplikasi (201)');
    const mine = await request('GET', '/reports', { token: tc });
    assert(
      mine.status === 200 && JSON.stringify(mine.body.data).includes(report.body.data.report_id),
      'komplain tampil di riwayat pelanggan (Pusat Bantuan)'
    );

    const disputes = (await request('GET', '/admin/disputes', { token: ta })).body.data;
    const found = (Array.isArray(disputes) ? disputes : disputes.cases || []).find(
      (c) => c.case_id === report.body.data.report_id || c.case_id === orderId
    );
    assert(!!found, 'komplain muncul di pusat sengketa admin');
    assert(Number(found.nilai_escrow) === 50000, 'nilai escrow di sengketa = Rp 50.000');

    const verdict = await request('POST', `/admin/disputes/${found.case_id}/verdict`, {
      token: ta,
      body: { verdict: 'REFUND_100', notes: 'Hasil tidak sesuai brief; dana dikembalikan.' },
    });
    assert(verdict.status === 200, 'admin memutus REFUND_100 (200)');

    const detail = await request('GET', `/orders/${orderId}`, { token: tc });
    assert(detail.body.data.status_kode === 'cancelled', 'order di aplikasi menjadi Dibatalkan');
    const walletAfter = (await request('GET', '/payments/wallet', { token: tc })).body.data;
    assert(Number(walletAfter.saldo_dompet) === saldoBefore + 50000, 'dana Rp 50.000 kembali ke dompet pelanggan');

    const again = await request('POST', `/admin/disputes/${found.case_id}/verdict`, {
      token: ta,
      body: { verdict: 'RELEASE_100', notes: 'Putusan kedua yang bertentangan' },
    });
    assert(again.status === 409, 'putusan kedua ditolak (409)');
    const providerWallet = (await request('GET', '/payments/wallet', { token: tp })).body.data;
    assert(Number(providerWallet.saldo_dompet) === 100000, 'penyedia tidak ikut dibayar setelah refund');
    const walletTwice = (await request('GET', '/payments/wallet', { token: tc })).body.data;
    assert(
      Number(walletTwice.saldo_dompet) === saldoBefore + 50000,
      'putusan ganda tidak menggandakan refund'
    );

    const nonAdmin = await request('GET', '/admin/disputes', { token: tc });
    assert(nonAdmin.status === 403, 'pengguna biasa tidak boleh membuka sengketa admin (403)');

    console.log('=== SEMUA UJI SINKRON KOMPLAIN & SENGKETA LULUS ===');
  } finally {
    server.close();
    await db.pool.end();
  }
}

run().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
