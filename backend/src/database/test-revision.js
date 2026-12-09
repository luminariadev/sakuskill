/**
 * Verifikasi QA 2 #1: pengajuan revisi hasil kerja tersimpan di server.
 *
 * Alur: pesanan → diterima → dibayar (simulasi) → dikerjakan → hasil dikirim
 * → pelanggan minta revisi (2x) → kuota habis (409). Juga memastikan hanya
 * pelanggan yang boleh, status harus 'completion_requested', dan catatan
 * revisi masuk ke chat pesanan agar terlihat oleh penyedia.
 *
 *   npm run test:revision
 */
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
    console.log('=== UJI REVISI HASIL KERJA (QA 2 #1) ===');
    const ts = Date.now();
    const password = 'PasswordAman123!';
    const reg = (nama, email) =>
      request('POST', '/auth/register', { body: { nama, email, kata_sandi: password } });
    const provider = (await reg('Penyedia Revisi', `penyedia.rev.${ts}@example.com`)).body.data;
    const customer = (await reg('Pelanggan Revisi', `pelanggan.rev.${ts}@example.com`)).body.data;
    const tp = provider.token;
    const tc = customer.token;

    const gig = await request('POST', '/gigs', {
      token: tp,
      body: {
        judul: 'Desain Poster Uji Revisi',
        deskripsi: 'Desain poster acara untuk pengujian alur revisi hasil kerja.',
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
    assert(order.body.data.revisi?.sisa_kesempatan === 2, 'order baru punya kuota revisi 2');

    const early = await request('POST', `/orders/${orderId}/revision`, {
      token: tc,
      body: { catatan_revisi: 'Warna latar terlalu gelap, mohon diterangkan.' },
    });
    assert(early.status === 409, 'revisi sebelum hasil dikirim ditolak (409)');

    await request('POST', `/orders/${orderId}/accept`, { token: tp });
    await request('POST', '/payments', { token: tc, body: { order_id: orderId } });
    await request('POST', `/payments/${orderId}/simulate-success`, { token: tc });
    await request('POST', `/orders/${orderId}/start`, { token: tp });

    const deliver = () =>
      request('POST', `/orders/${orderId}/request-completion`, {
        token: tp,
        body: { tautan_berkas: 'https://drive.google.com/poster-uji', catatan_penyedia: 'Hasil terlampir.' },
      });
    const sent = await deliver();
    assert(sent.body.data.status_kode === 'completion_requested', 'penyedia mengirim hasil kerja');

    const byProvider = await request('POST', `/orders/${orderId}/revision`, {
      token: tp,
      body: { catatan_revisi: 'Penyedia mencoba meminta revisi sendiri.' },
    });
    assert(byProvider.status === 403, 'penyedia tidak boleh meminta revisi (403)');

    const shortNote = await request('POST', `/orders/${orderId}/revision`, {
      token: tc,
      body: { catatan_revisi: 'jelek' },
    });
    assert(shortNote.status === 422, 'catatan revisi < 10 karakter ditolak (422)');

    const rev1 = await request('POST', `/orders/${orderId}/revision`, {
      token: tc,
      body: { catatan_revisi: 'Warna latar terlalu gelap, mohon diterangkan.' },
    });
    assert(rev1.status === 200, 'revisi pertama diterima (200)');
    assert(rev1.body.data.status_kode === 'in_progress', 'order kembali ke Dikerjakan');
    assert(rev1.body.data.revisi.sisa_kesempatan === 1, 'kuota revisi menjadi 1');

    // Inti bug QA: setelah dibuka ulang, revisi harus tetap tersimpan.
    const detailCustomer = await request('GET', `/orders/${orderId}`, { token: tc });
    assert(detailCustomer.body.data.revisi.sisa_kesempatan === 1, 'detail pelanggan: kuota tetap 1 saat dibuka ulang');
    const listProvider = await request('GET', '/orders?role=penyedia', { token: tp });
    const forProvider = listProvider.body.data.find((o) => o.order_id === orderId);
    assert(forProvider.status_kode === 'in_progress', 'penyedia melihat pesanan kembali Dikerjakan');
    assert(
      forProvider.revisi.catatan_terakhir === 'Warna latar terlalu gelap, mohon diterangkan.',
      'penyedia melihat catatan revisi'
    );
    const messages = await request('GET', `/orders/${orderId}/messages`, { token: tp });
    assert(
      messages.body.data.some((m) => m.isi_pesan.includes('Permintaan revisi (1/2)')),
      'catatan revisi masuk ke chat pesanan'
    );

    await deliver();
    const rev2 = await request('POST', `/orders/${orderId}/revision`, {
      token: tc,
      body: { catatan_revisi: 'Ukuran judul diperbesar sedikit lagi ya.' },
    });
    assert(rev2.body.data.revisi.sisa_kesempatan === 0, 'revisi kedua diterima, kuota 0');

    await deliver();
    const rev3 = await request('POST', `/orders/${orderId}/revision`, {
      token: tc,
      body: { catatan_revisi: 'Satu revisi lagi melebihi kuota yang tersedia.' },
    });
    assert(rev3.status === 409 && rev3.body.error.code === 'REVISION_QUOTA_EXHAUSTED', 'revisi ketiga ditolak: kuota habis (409)');

    const done = await request('POST', `/orders/${orderId}/complete`, { token: tc });
    assert(done.body.data.status_kode === 'completed', 'pesanan tetap bisa diselesaikan setelah revisi');

    console.log('\n=== SEMUA UJI REVISI LULUS ===');
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  } finally {
    server.close();
    await db.end?.();
  }
}

run();
