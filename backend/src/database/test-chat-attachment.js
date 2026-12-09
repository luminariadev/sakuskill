/**
 * Verifikasi lampiran chat pesanan dan status "Online" (terakhir_aktif).
 * Kontrak: docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md
 *
 *   npm run test:chat
 */
// Skrip ini mendaftar akun lewat API dan butuh token langsung: matikan verifikasi email.
process.env.EMAIL_VERIFICATION_ENABLED = 'false';
const app = require('../app');
const db = require('../config/database');

function assert(cond, message) {
  if (!cond) throw new Error('GAGAL: ' + message);
  console.log('  ✓ ' + message);
}

const PNG_1PX =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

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
    console.log('=== UJI LAMPIRAN CHAT & STATUS ONLINE ===');
    const ts = Date.now();
    const password = 'PasswordAman123!';
    const reg = (nama, email) =>
      request('POST', '/auth/register', { body: { nama, email, kata_sandi: password } });
    const provider = (await reg('Penyedia Lampiran', `penyedia.lmp.${ts}@example.com`)).body.data;
    const customer = (await reg('Pelanggan Lampiran', `pelanggan.lmp.${ts}@example.com`)).body.data;
    const outsider = (await reg('Orang Luar', `luar.lmp.${ts}@example.com`)).body.data;
    const tp = provider.token;
    const tc = customer.token;

    const gig = await request('POST', '/gigs', {
      token: tp,
      body: {
        judul: 'Desain Poster Uji Lampiran',
        deskripsi: 'Desain poster acara untuk pengujian lampiran chat pesanan.',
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
    const msgPath = `/orders/${orderId}/messages`;

    const lampiran = {
      nama: 'referensi.png',
      tipe: 'image/png',
      ukuran: Buffer.from(PNG_1PX, 'base64').length,
      data: `data:image/png;base64,${PNG_1PX}`,
    };

    // --- Lampiran ---
    const withBoth = await request('POST', msgPath, {
      token: tc,
      body: { isi_pesan: 'Ini contoh desainnya', lampiran },
    });
    assert(withBoth.status === 201, 'teks + lampiran diterima (201)');
    assert(withBoth.body.data.lampiran?.nama === 'referensi.png', 'respons memuat lampiran.nama');
    assert(withBoth.body.data.lampiran?.data === lampiran.data, 'respons memuat lampiran.data');
    assert(withBoth.body.data.isi_pesan === 'Ini contoh desainnya', 'isi_pesan tetap ada');

    const onlyFile = await request('POST', msgPath, { token: tp, body: { lampiran } });
    assert(onlyFile.status === 201, 'lampiran tanpa teks diterima (201)');
    assert(onlyFile.body.data.isi_pesan === null, 'isi_pesan null bila hanya lampiran');

    const plain = await request('POST', msgPath, { token: tc, body: { isi_pesan: 'Halo biasa' } });
    assert(plain.status === 201 && plain.body.data.lampiran === null, 'pesan teks biasa → lampiran null');

    const empty = await request('POST', msgPath, { token: tc, body: {} });
    assert(empty.status === 422, 'tanpa teks dan tanpa lampiran ditolak (422)');
    const blank = await request('POST', msgPath, { token: tc, body: { isi_pesan: '   ' } });
    assert(blank.status === 422, 'teks spasi saja ditolak (422)');

    const badType = await request('POST', msgPath, {
      token: tc,
      body: { lampiran: { ...lampiran, nama: 'virus.exe', tipe: 'application/x-msdownload' } },
    });
    assert(badType.status === 422, 'tipe di luar daftar ditolak (422)');

    const badPrefix = await request('POST', msgPath, {
      token: tc,
      body: { lampiran: { ...lampiran, data: `data:image/jpeg;base64,${PNG_1PX}` } },
    });
    assert(badPrefix.status === 422, 'prefix data URI tidak cocok dengan tipe ditolak (422)');

    const badBase64 = await request('POST', msgPath, {
      token: tc,
      body: { lampiran: { ...lampiran, data: 'data:image/png;base64,###bukan-base64###' } },
    });
    assert(badBase64.status === 422, 'data bukan base64 ditolak (422)');

    const bigRaw = Buffer.alloc(1500000, 1).toString('base64');
    const tooBig = await request('POST', msgPath, {
      token: tc,
      body: {
        lampiran: { nama: 'besar.png', tipe: 'image/png', ukuran: 1000, data: `data:image/png;base64,${bigRaw}` },
      },
    });
    assert(tooBig.status === 422, 'ukuran asli > 1,4 MB ditolak walau klien melaporkan kecil (422)');

    const outsiderTry = await request('POST', msgPath, { token: outsider.token, body: { lampiran } });
    assert(outsiderTry.status === 403, 'orang luar tidak boleh kirim lampiran (403)');
    const outsiderRead = await request('GET', msgPath, { token: outsider.token });
    assert(outsiderRead.status === 403, 'orang luar tidak boleh membaca chat (403)');

    const list = await request('GET', msgPath, { token: tp });
    assert(list.status === 200 && list.body.data.length === 3, 'daftar pesan berisi 3 pesan sah');
    assert(list.body.data[0].lampiran?.tipe === 'image/png', 'daftar pesan memuat lampiran');
    assert(list.body.data[2].lampiran === null, 'pesan teks di daftar → lampiran null');

    // --- Daftar pesanan: pratinjau pesan terakhir ---
    const inbox = await request('GET', '/orders', { token: tc });
    const mine = inbox.body.data.find((o) => o.order_id === orderId);
    assert(mine?.pesan_terakhir?.isi_pesan === 'Halo biasa', 'pratinjau pesan terakhir = teks terbaru');
    await request('POST', msgPath, { token: tp, body: { lampiran } });
    const inbox2 = await request('GET', '/orders', { token: tc });
    const mine2 = inbox2.body.data.find((o) => o.order_id === orderId);
    assert(
      typeof mine2?.pesan_terakhir?.isi_pesan === 'string' && mine2.pesan_terakhir.isi_pesan.length > 0,
      'pratinjau pesan terakhir tidak kosong untuk pesan hanya-lampiran'
    );

    // --- Status online ---
    const detail = await request('GET', `/orders/${orderId}`, { token: tc });
    assert('terakhir_aktif_pelanggan' in detail.body.data, 'detail order memuat terakhir_aktif_pelanggan');
    assert('terakhir_aktif_penyedia' in detail.body.data, 'detail order memuat terakhir_aktif_penyedia');
    await new Promise((r) => setTimeout(r, 400)); // pembaruan presence tidak ditunggu request
    const detail2 = await request('GET', `/orders/${orderId}`, { token: tc });
    const aktif = new Date(detail2.body.data.terakhir_aktif_penyedia).getTime();
    assert(Date.now() - aktif < 60000, 'penyedia yang baru memakai API tercatat aktif < 1 menit');
    const listAktif = inbox2.body.data.find((o) => o.order_id === orderId);
    assert('terakhir_aktif_penyedia' in listAktif, 'daftar order memuat terakhir_aktif_penyedia');

    console.log('=== SEMUA UJI LAMPIRAN CHAT & STATUS ONLINE LULUS ===');
  } finally {
    server.close();
    await db.pool.end();
  }
}

run().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
