const db = require('../../config/database');

const MVP_DISCLAIMER = {
  is_simulasi_mvp: true,
  bukan_uang_sungguhan: true,
  bukan_escrow_nyata: true,
  midtrans_ditunda: false,
  midtrans_sandbox_aktif: true,
  keterangan:
    'Mendukung pembayaran Saldo Dompet uji coba & Midtrans Sandbox (bukan uang sungguhan). Dana simulasi dilepas ke saldo penyedia setelah pekerjaan selesai.',
};

class PaymentsRepository {
  async findOrderById(orderId) {
    const sql = `
      SELECT
        o.order_id, o.listing_id, o.pelanggan_id, o.penyedia_id,
        o.snapshot_judul, o.harga_kesepakatan, o.status_pesanan, o.status_kode,
        o.batas_pembayaran, o.alasan_pembatalan,
        up.nama AS nama_pelanggan, up.email AS email_pelanggan,
        uj.nama AS nama_penyedia, uj.email AS email_penyedia
      FROM orders o
      JOIN users up ON up.user_id = o.pelanggan_id
      JOIN users uj ON uj.user_id = o.penyedia_id
      WHERE o.order_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [orderId]);
    return rows[0] || null;
  }

  async expireOrderIfPaymentDeadlinePassed(orderId) {
    const { rows } = await db.query(
      `UPDATE orders o
       SET status_pesanan = 'Dibatalkan',
           status_kode = 'cancelled',
           alasan_pembatalan = COALESCE(o.alasan_pembatalan, 'Batas waktu pembayaran 24 jam telah berakhir.'),
           diubah_pada = NOW()
       WHERE o.order_id = $1
         AND o.status_kode = 'accepted'
         AND o.batas_pembayaran IS NOT NULL
         AND o.batas_pembayaran <= NOW()
         AND NOT EXISTS (
           SELECT 1 FROM payments p WHERE p.order_id = o.order_id AND p.status_kode = 'success'
         )
       RETURNING order_id, pelanggan_id`,
      [orderId]
    );
    if (rows.length > 0) {
      await this.writeAuditLog({
        aktorId: rows[0].pelanggan_id,
        aksi: 'AUTO_CANCEL_PAYMENT_TIMEOUT_24H',
        objekId: orderId,
        statusSebelum: 'accepted',
        statusSesudah: 'cancelled',
      });
      return true;
    }
    return false;
  }

  async findByOrderId(orderId) {
    const sql = `
      SELECT
        p.*,
        o.snapshot_judul AS judul_order,
        o.status_kode AS order_status_kode,
        o.status_pesanan AS order_status_label,
        up.nama AS nama_pelanggan,
        uj.nama AS nama_penyedia
      FROM payments p
      JOIN orders o ON o.order_id = p.order_id
      JOIN users up ON up.user_id = p.pelanggan_id
      JOIN users uj ON uj.user_id = p.penyedia_id
      WHERE p.order_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [orderId]);
    return rows[0] ? this.formatPayment(rows[0]) : null;
  }

  async findByMidtransOrderId(midtransOrderId) {
    const sql = `
      SELECT
        p.*,
        o.snapshot_judul AS judul_order,
        o.status_kode AS order_status_kode,
        o.status_pesanan AS order_status_label,
        up.nama AS nama_pelanggan,
        uj.nama AS nama_penyedia
      FROM payments p
      JOIN orders o ON o.order_id = p.order_id
      JOIN users up ON up.user_id = p.pelanggan_id
      JOIN users uj ON uj.user_id = p.penyedia_id
      WHERE p.midtrans_order_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [midtransOrderId]);
    return rows[0] ? this.formatPayment(rows[0]) : null;
  }

  formatPayment(row) {
    return {
      payment_id: row.payment_id,
      order_id: row.order_id,
      pelanggan_id: row.pelanggan_id,
      penyedia_id: row.penyedia_id,
      nama_pelanggan: row.nama_pelanggan,
      nama_penyedia: row.nama_penyedia,
      judul_order: row.judul_order,
      metode_simulasi: row.metode_simulasi,
      nominal: row.nominal,
      mata_uang: row.mata_uang,
      status_kode: row.status_kode,
      status_pembayaran: row.status_pembayaran,
      referensi_simulasi: row.referensi_simulasi,
      catatan_simulasi: row.catatan_simulasi,
      jumlah_percobaan: row.jumlah_percobaan,
      midtrans_order_id: row.midtrans_order_id || null,
      midtrans_token: row.midtrans_token || null,
      midtrans_redirect_url: row.midtrans_redirect_url || null,
      disimulasikan_pada: row.disimulasikan_pada,
      dibuat_pada: row.dibuat_pada,
      diubah_pada: row.diubah_pada,
      relasi_order: {
        order_id: row.order_id,
        order_status_kode: row.order_status_kode,
        order_status_label: row.order_status_label,
        boleh_lanjut_in_progress: row.status_kode === 'success',
      },
      disclaimer_mvp: MVP_DISCLAIMER,
    };
  }

  async createOrResetPendingPayment({
    orderId,
    pelangganId,
    penyediaId,
    metodeSimulasi,
    nominal,
    referensiSimulasi,
    catatanSimulasi,
    midtransOrderId = null,
    midtransToken = null,
    midtransRedirectUrl = null,
  }) {
    const sql = `
      INSERT INTO payments (
        order_id, pelanggan_id, penyedia_id, metode_simulasi, nominal,
        status_kode, status_pembayaran, referensi_simulasi, catatan_simulasi,
        midtrans_order_id, midtrans_token, midtrans_redirect_url,
        jumlah_percobaan, is_simulasi_mvp, disimulasikan_pada, dibuat_pada, diubah_pada
      )
      VALUES (
        $1, $2, $3, $4, $5, 'pending', 'Menunggu', $6, $7, $8, $9, $10, 1, TRUE, NULL, NOW(), NOW()
      )
      ON CONFLICT (order_id)
      DO UPDATE SET
        metode_simulasi = EXCLUDED.metode_simulasi,
        nominal = EXCLUDED.nominal,
        status_kode = 'pending',
        status_pembayaran = 'Menunggu',
        referensi_simulasi = EXCLUDED.referensi_simulasi,
        catatan_simulasi = EXCLUDED.catatan_simulasi,
        midtrans_order_id = COALESCE(EXCLUDED.midtrans_order_id, payments.midtrans_order_id),
        midtrans_token = COALESCE(EXCLUDED.midtrans_token, payments.midtrans_token),
        midtrans_redirect_url = COALESCE(EXCLUDED.midtrans_redirect_url, payments.midtrans_redirect_url),
        jumlah_percobaan = payments.jumlah_percobaan + 1,
        disimulasikan_pada = NULL,
        diubah_pada = NOW()
      RETURNING order_id;
    `;
    await db.query(sql, [
      orderId,
      pelangganId,
      penyediaId,
      metodeSimulasi,
      nominal,
      referensiSimulasi,
      catatanSimulasi || 'Sesi simulasi pembayaran MVP dibuat (status awal: pending).',
      midtransOrderId,
      midtransToken,
      midtransRedirectUrl,
    ]);
    return this.findByOrderId(orderId);
  }

  /**
   * Memulai ulang jendela tenggat pengerjaan sejak pembayaran escrow berhasil
   * agar durasi kerja yang disepakati (mis. 1 hari penuh) tidak tergerus selama menunggu pembayaran.
   */
  async resetDeadlineOnPaymentSuccess(orderId, queryable = db) {
    await queryable.query(
      `WITH baseline AS (
         SELECT
           o.order_id,
           o.tenggat_pekerjaan,
           COALESCE(
             (SELECT p.dibuat_pada FROM order_proposals p WHERE p.order_id = o.order_id ORDER BY p.dibuat_pada DESC LIMIT 1),
             o.dibuat_pada
           ) AS dur_start
         FROM orders o
         WHERE o.order_id = $1
       ),
       computed AS (
         SELECT
           order_id,
           GREATEST(
             1,
             ROUND(EXTRACT(EPOCH FROM (tenggat_pekerjaan - dur_start)) / 86400.0)::int
           ) AS agreed_days,
           EXTRACT(EPOCH FROM (tenggat_pekerjaan - dur_start)) AS raw_seconds
         FROM baseline
         WHERE tenggat_pekerjaan > dur_start
           AND tenggat_pekerjaan > NOW() - INTERVAL '14 days'
       )
       UPDATE orders o
       SET tenggat_pekerjaan = CASE
             WHEN c.raw_seconds >= 43200 THEN NOW() + (c.agreed_days * INTERVAL '1 day')
             ELSE NOW() + (c.raw_seconds * INTERVAL '1 second')
           END,
           diubah_pada = NOW()
       FROM computed c
       WHERE o.order_id = c.order_id
         AND o.status_kode = 'accepted'`,
      [orderId]
    );
  }

  async updateSimulationStatus(orderId, { statusKode, statusPembayaran, catatanSimulasi }) {
    const sql = `
      UPDATE payments
      SET status_kode = $1,
          status_pembayaran = $2,
          catatan_simulasi = COALESCE($3, catatan_simulasi),
          disimulasikan_pada = NOW(),
          diubah_pada = NOW()
      WHERE order_id = $4;
    `;
    await db.query(sql, [statusKode, statusPembayaran, catatanSimulasi || null, orderId]);
    if (statusKode === 'success') {
      await this.resetDeadlineOnPaymentSuccess(orderId);
    }
    return this.findByOrderId(orderId);
  }

  /**
   * Bayar pesanan secara atomik dari saldo dompet pelanggan ke rekening escrow simulasi.
   */
  async payOrderFromWallet({ order, userId, referensiSimulasi }) {
    const nominal = Math.round(Number(order.harga_kesepakatan) || 0);
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');

      const { rows: lockedOrders } = await client.query(
        'SELECT status_kode FROM orders WHERE order_id = $1 FOR UPDATE',
        [order.order_id]
      );
      if (!lockedOrders[0] || lockedOrders[0].status_kode !== 'accepted') {
        const err = new Error('Status pesanan sudah berubah dan tidak menunggu pembayaran.');
        err.code = 'INVALID_ORDER_STATE_FOR_PAYMENT';
        err.statusCode = 400;
        throw err;
      }

      const { rows: existingPay } = await client.query(
        'SELECT payment_id, status_kode FROM payments WHERE order_id = $1 FOR UPDATE',
        [order.order_id]
      );
      if (existingPay[0] && existingPay[0].status_kode === 'success') {
        const err = new Error('Pesanan ini sudah berhasil dibayar sebelumnya.');
        err.code = 'PAYMENT_ALREADY_SUCCESS';
        err.statusCode = 409;
        throw err;
      }

      const { rows: existingDebit } = await client.query(
        'SELECT 1 FROM wallet_mutations WHERE referensi = $1 LIMIT 1',
        [`DEBIT-${order.order_id}`]
      );
      if (existingDebit.length > 0) {
        const err = new Error('Pesanan ini sudah berhasil dibayar sebelumnya.');
        err.code = 'PAYMENT_ALREADY_SUCCESS';
        err.statusCode = 409;
        throw err;
      }

      const { rows: debitedUsers } = await client.query(
        `UPDATE users
         SET saldo_dompet = saldo_dompet - $1
         WHERE user_id = $2 AND saldo_dompet >= $1
         RETURNING saldo_dompet`,
        [nominal, userId]
      );

      if (debitedUsers.length === 0) {
        const { rows: balRows } = await client.query(
          'SELECT COALESCE(saldo_dompet, 0) AS saldo_dompet FROM users WHERE user_id = $1 LIMIT 1',
          [userId]
        );
        const currentBal = Number(balRows[0]?.saldo_dompet || 0);
        const err = new Error(
          `Saldo Dompet Anda (Rp ${currentBal.toLocaleString('id-ID')}) tidak mencukupi untuk membayar Rp ${nominal.toLocaleString('id-ID')}. Gunakan Midtrans Sandbox atau lakukan Top Up saldo.`
        );
        err.code = 'INSUFFICIENT_WALLET_BALANCE';
        err.statusCode = 400;
        throw err;
      }

      const shortId = order.order_id.split('-')[0].toUpperCase();
      await client.query(
        `INSERT INTO payments (
          order_id, pelanggan_id, penyedia_id, metode_simulasi, nominal,
          status_kode, status_pembayaran, referensi_simulasi, catatan_simulasi,
          jumlah_percobaan, is_simulasi_mvp, disimulasikan_pada, dibuat_pada, diubah_pada
        )
        VALUES ($1, $2, $3, 'SALDO_DOMPET', $4, 'success', 'Berhasil', $5, $6, 1, TRUE, NOW(), NOW(), NOW())
        ON CONFLICT (order_id)
        DO UPDATE SET
          metode_simulasi = 'SALDO_DOMPET',
          nominal = EXCLUDED.nominal,
          status_kode = 'success',
          status_pembayaran = 'Berhasil',
          referensi_simulasi = EXCLUDED.referensi_simulasi,
          catatan_simulasi = EXCLUDED.catatan_simulasi,
          jumlah_percobaan = payments.jumlah_percobaan + 1,
          disimulasikan_pada = NOW(),
          diubah_pada = NOW()`,
        [
          order.order_id,
          order.pelanggan_id,
          order.penyedia_id,
          nominal,
          referensiSimulasi,
          'Pembayaran lunas menggunakan Saldo Dompet SakuSkill. Dana ditahan aman di Escrow sampai proyek selesai.',
        ]
      );

      await client.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'escrow_debit', $2, $3, $4, $5)
         ON CONFLICT (referensi) DO NOTHING`,
        [
          userId,
          -nominal,
          'Pembayaran Pesanan (Escrow)',
          `${order.snapshot_judul} · ORD-${shortId}`,
          `DEBIT-${order.order_id}`,
        ]
      );

      await this.resetDeadlineOnPaymentSuccess(order.order_id, client);

      await client.query('COMMIT');
      const payment = await this.findByOrderId(order.order_id);
      return {
        payment,
        saldo_dompet: Number(debitedUsers[0].saldo_dompet),
      };
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  /**
   * Melepas dana ke saldo penyedia saat order selesai (idempoten).
   */
  async releaseEscrowToProviderWallet(order) {
    const payment = await this.findByOrderId(order.order_id);
    if (!payment || payment.status_kode !== 'success') return null;

    const nominal = Math.round(Number(payment.nominal ?? order.harga_kesepakatan) || 0);
    if (nominal <= 0) return null;

    const ref = `RELEASE-${order.order_id}`;
    const shortId = order.order_id.split('-')[0].toUpperCase();
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      const { rowCount } = await client.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'escrow_release', $2, $3, $4, $5)
         ON CONFLICT (referensi) DO NOTHING`,
        [
          order.penyedia_id,
          nominal,
          'Dana Escrow Dilepas',
          `${order.snapshot_judul} · ORD-${shortId}`,
          ref,
        ]
      );

      if (rowCount > 0) {
        await client.query(
          'UPDATE users SET saldo_dompet = COALESCE(saldo_dompet, 0) + $1 WHERE user_id = $2',
          [nominal, order.penyedia_id]
        );
      }

      await client.query('COMMIT');
      return nominal;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  /**
   * Mengembalikan dana ke saldo pelanggan jika order yang sudah dibayar dibatalkan/ditolak (idempoten).
   */
  async refundEscrowToCustomerWallet(order) {
    const payment = await this.findByOrderId(order.order_id);
    if (!payment || payment.status_kode !== 'success') return null;

    const nominal = Math.round(Number(payment.nominal ?? order.harga_kesepakatan) || 0);
    if (nominal <= 0) return null;

    const ref = `REFUND-${order.order_id}`;
    const shortId = order.order_id.split('-')[0].toUpperCase();
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      const { rowCount } = await client.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'escrow_refund', $2, $3, $4, $5)
         ON CONFLICT (referensi) DO NOTHING`,
        [
          order.pelanggan_id,
          nominal,
          'Pengembalian Dana Escrow',
          `${order.snapshot_judul} · ORD-${shortId}`,
          ref,
        ]
      );

      if (rowCount > 0) {
        await client.query(
          'UPDATE users SET saldo_dompet = COALESCE(saldo_dompet, 0) + $1 WHERE user_id = $2',
          [nominal, order.pelanggan_id]
        );
      }

      await client.query('COMMIT');
      return nominal;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async getWalletSummary(userId) {
    const [userRes, mutRes] = await Promise.all([
      db.query('SELECT COALESCE(saldo_dompet, 100000.00) AS saldo_dompet FROM users WHERE user_id = $1 LIMIT 1', [userId]),
      db.query(
        `SELECT mutation_id, tipe, nominal, judul, catatan, referensi, dibuat_pada
         FROM wallet_mutations
         WHERE user_id = $1
         ORDER BY dibuat_pada DESC
         LIMIT 40`,
        [userId]
      ),
    ]);
    return {
      saldo_dompet: Number(userRes.rows[0]?.saldo_dompet ?? 100000),
      mutations: mutRes.rows.map((m) => ({
        mutation_id: m.mutation_id,
        tipe: m.tipe,
        nominal: Number(m.nominal || 0),
        judul: m.judul,
        catatan: m.catatan || '',
        referensi: m.referensi || '',
        dibuat_pada: m.dibuat_pada,
      })),
    };
  }

  async withdrawFromWallet({ userId, nominal, methodLabel, destinationAccount }) {
    const amount = Math.round(Number(nominal) || 0);
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      const { rows } = await client.query(
        `UPDATE users
         SET saldo_dompet = saldo_dompet - $1
         WHERE user_id = $2 AND saldo_dompet >= $1
         RETURNING saldo_dompet`,
        [amount, userId]
      );
      if (rows.length === 0) {
        const err = new Error('Saldo dompet tidak mencukupi untuk penarikan ini.');
        err.code = 'INSUFFICIENT_WALLET_BALANCE';
        err.statusCode = 400;
        throw err;
      }

      const ref = `WD-${userId.slice(0, 8)}-${Date.now()}`;
      await client.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'withdraw', $2, 'Penarikan Dana', $3, $4)`,
        [userId, -amount, `${methodLabel} · ${destinationAccount}`, ref]
      );

      await client.query('COMMIT');
      return { saldo_dompet: Number(rows[0].saldo_dompet), referensi: ref };
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async creditWalletTopup({ userId, nominal, referensi, catatan }) {
    const amount = Math.round(Number(nominal) || 0);
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      const { rowCount } = await client.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'topup', $2, 'Top Up Dompet (Midtrans Sandbox)', $3, $4)
         ON CONFLICT (referensi) DO NOTHING`,
        [userId, amount, catatan || `Top Up Midtrans Sandbox (${referensi})`, referensi]
      );

      let newBalance = null;
      if (rowCount > 0) {
        const { rows } = await client.query(
          'UPDATE users SET saldo_dompet = COALESCE(saldo_dompet, 0) + $1 WHERE user_id = $2 RETURNING saldo_dompet',
          [amount, userId]
        );
        newBalance = Number(rows[0]?.saldo_dompet ?? 0);
      } else {
        const { rows } = await client.query(
          'SELECT COALESCE(saldo_dompet, 0) AS saldo_dompet FROM users WHERE user_id = $1 LIMIT 1',
          [userId]
        );
        newBalance = Number(rows[0]?.saldo_dompet ?? 0);
      }

      await client.query('COMMIT');
      return { credited: rowCount > 0, saldo_dompet: newBalance };
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async listByUser(userId) {
    const sql = `
      SELECT
        p.*,
        o.snapshot_judul AS judul_order,
        o.status_kode AS order_status_kode,
        o.status_pesanan AS order_status_label,
        up.nama AS nama_pelanggan,
        uj.nama AS nama_penyedia
      FROM payments p
      JOIN orders o ON o.order_id = p.order_id
      JOIN users up ON up.user_id = p.pelanggan_id
      JOIN users uj ON uj.user_id = p.penyedia_id
      WHERE p.pelanggan_id = $1 OR p.penyedia_id = $1
      ORDER BY p.dibuat_pada DESC;
    `;
    const { rows } = await db.query(sql, [userId]);
    return rows.map((r) => this.formatPayment(r));
  }

  async writeAuditLog({ aktorId, aksi, objekId, statusSebelum, statusSesudah }) {
    await db.query(
      `INSERT INTO audit_logs (aktor_id, aksi, objek_tipe, objek_id, status_sebelum, status_sesudah)
       VALUES ($1, $2, 'PaymentsSimulationMVP', $3, $4, $5)`,
      [aktorId || null, aksi, objekId, statusSebelum, statusSesudah]
    );
  }
}

module.exports = new PaymentsRepository();
