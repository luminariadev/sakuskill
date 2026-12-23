const db = require('../../config/database');

class OrdersRepository {
  async findGigForOrder(listingId) {
    const sql = `
      SELECT listing_id, penyedia_id, judul, deskripsi, harga, tipe_penawaran, status
      FROM service_listings
      WHERE listing_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [listingId]);
    return rows[0] || null;
  }

  async findActiveOrderForListing(pelangganId, listingId, { onlyInquiry = false } = {}) {
    const sql = `
      SELECT order_id
      FROM orders
      WHERE pelanggan_id = $1
        AND listing_id = $2
        AND status_kode NOT IN ('completed', 'rejected', 'cancelled')
        ${onlyInquiry ? 'AND is_inquiry = TRUE' : ''}
      ORDER BY dibuat_pada DESC
      LIMIT 1;
    `;
    const { rows } = await db.query(sql, [pelangganId, listingId]);
    if (!rows.length) return null;
    return this.findById(rows[0].order_id);
  }

  async expireOverdueUnpaidOrders({ orderId = null, userId = null } = {}) {
    const params = [];
    const extra = [];
    if (orderId) {
      params.push(orderId);
      extra.push(`o.order_id = $${params.length}`);
    }
    if (userId) {
      params.push(userId);
      extra.push(`(o.pelanggan_id = $${params.length} OR o.penyedia_id = $${params.length})`);
    }
    const extraSql = extra.length ? `AND ${extra.join(' AND ')}` : '';
    const sql = `
      UPDATE orders o
      SET status_pesanan = 'Dibatalkan',
          status_kode = 'cancelled',
          alasan_pembatalan = COALESCE(o.alasan_pembatalan, 'Batas waktu pembayaran 24 jam telah berakhir.'),
          diubah_pada = NOW()
      WHERE o.status_kode = 'accepted'
        AND o.batas_pembayaran IS NOT NULL
        AND o.batas_pembayaran <= NOW()
        AND NOT EXISTS (
          SELECT 1 FROM payments p
          WHERE p.order_id = o.order_id AND p.status_kode = 'success'
        )
        ${extraSql}
      RETURNING o.order_id, o.pelanggan_id;
    `;
    const { rows } = await db.query(sql, params);
    for (const row of rows) {
      await this.writeAuditLog({
        aktorId: row.pelanggan_id,
        aksi: 'AUTO_CANCEL_PAYMENT_TIMEOUT_24H',
        objekId: row.order_id,
        statusSebelum: 'accepted',
        statusSesudah: 'cancelled',
      });
    }
    return rows;
  }

  async createOrder({
    listingId,
    pelangganId,
    penyediaId,
    snapshotJudul,
    snapshotHarga,
    snapshotKetentuan,
    ruangLingkup,
    hargaKesepakatan,
    tenggatPekerjaan,
    isInquiry = false,
  }) {
    const sql = `
      INSERT INTO orders (
        listing_id, pelanggan_id, penyedia_id,
        snapshot_judul, snapshot_harga, snapshot_ketentuan,
        catatan_kebutuhan, ruang_lingkup, harga_kesepakatan, tenggat_pekerjaan,
        status_pesanan, status_kode, is_inquiry
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
      RETURNING order_id;
    `;
    const { rows } = await db.query(sql, [
      listingId,
      pelangganId,
      penyediaId,
      snapshotJudul,
      snapshotHarga,
      snapshotKetentuan,
      ruangLingkup,
      ruangLingkup,
      hargaKesepakatan,
      tenggatPekerjaan,
      isInquiry ? 'Dalam Negosiasi' : 'Diajukan',
      isInquiry ? 'negotiating' : 'requested',
      Boolean(isInquiry),
    ]);
    return this.findById(rows[0].order_id);
  }

  async upgradeInquiryToOrder(orderId, { ruangLingkup, hargaKesepakatan, tenggatPekerjaan }) {
    await db.query(
      `UPDATE orders
       SET is_inquiry = FALSE,
           ruang_lingkup = $1,
           catatan_kebutuhan = $1,
           harga_kesepakatan = COALESCE($2, harga_kesepakatan),
           tenggat_pekerjaan = COALESCE($3, tenggat_pekerjaan),
           status_pesanan = 'Diajukan',
           status_kode = 'requested',
           diubah_pada = NOW()
       WHERE order_id = $4`,
      [ruangLingkup, hargaKesepakatan ?? null, tenggatPekerjaan ?? null, orderId]
    );
    return this.findById(orderId);
  }

  /** Bentuk yang dibaca aplikasi: { batas_maksimal, telah_digunakan, sisa_kesempatan, ... } */
  _buildRevisi(row) {
    const batas = Number(row.batas_revisi ?? 2);
    const terpakai = Number(row.revisi_terpakai ?? 0);
    return {
      batas_maksimal: batas,
      telah_digunakan: terpakai,
      sisa_kesempatan: Math.max(0, batas - terpakai),
      catatan_terakhir: row.catatan_revisi_terakhir || null,
      diminta_pada: row.revisi_diminta_pada || null,
    };
  }

  /**
   * Atomik: hanya berhasil bila order masih 'completion_requested' dan kuota
   * belum habis. Order kembali ke 'in_progress'. Return null bila gagal.
   */
  async requestRevision(orderId, catatanRevisi) {
    const { rows } = await db.query(
      `UPDATE orders
       SET status_kode = 'in_progress',
           status_pesanan = 'Dikerjakan',
           revisi_terpakai = revisi_terpakai + 1,
           catatan_revisi_terakhir = $2,
           revisi_diminta_pada = NOW(),
           diubah_pada = NOW()
       WHERE order_id = $1
         AND status_kode = 'completion_requested'
         AND revisi_terpakai < batas_revisi
       RETURNING order_id`,
      [orderId, catatanRevisi]
    );
    return rows.length ? this.findById(orderId) : null;
  }

  _buildDeliverable(row) {
    if (!row || (!row.tautan_berkas && !row.catatan_penyedia && !row.mockup_url)) {
      return null;
    }
    return {
      tautan_berkas: row.tautan_berkas || null,
      catatan_penyedia: row.catatan_penyedia || null,
      mockup_url: row.mockup_url || null,
      dikirim_pada: row.deliverable_dikirim_pada || null,
    };
  }

  async findById(orderId) {
    const sql = `
      SELECT
        o.order_id,
        o.listing_id,
        o.pelanggan_id,
        o.penyedia_id,
        o.snapshot_judul,
        o.snapshot_harga,
        o.snapshot_ketentuan,
        o.ruang_lingkup,
        o.catatan_kebutuhan,
        o.harga_kesepakatan,
        o.tenggat_pekerjaan,
        o.status_pesanan,
        o.status_kode,
        o.alasan_pembatalan,
        o.tautan_berkas,
        o.catatan_penyedia,
        o.mockup_url,
        o.deliverable_dikirim_pada,
        o.dikonfirmasi_selesai_pada,
        o.revisi_terpakai,
        o.batas_revisi,
        o.catatan_revisi_terakhir,
        o.revisi_diminta_pada,
        o.is_inquiry,
        o.batas_pembayaran,
        GREATEST(0, COALESCE(EXTRACT(EPOCH FROM (o.batas_pembayaran - NOW()))::int, 0)) AS detik_sisa_bayar_server,
        (o.status_kode = 'accepted' AND o.batas_pembayaran IS NOT NULL AND o.batas_pembayaran <= NOW()) AS payment_expired_server,
        o.dibuat_pada,
        o.diubah_pada,
        up.nama AS nama_pelanggan,
        uj.nama AS nama_penyedia,
        up.terakhir_aktif AS terakhir_aktif_pelanggan,
        uj.terakhir_aktif AS terakhir_aktif_penyedia,
        CASE
          WHEN up.foto_profil IS NOT NULL AND up.foto_profil <> ''
          THEN CONCAT('/users/', up.user_id, '/avatar?v=', MD5(up.foto_profil))
          ELSE NULL
        END AS foto_profil_pelanggan,
        CASE
          WHEN uj.foto_profil IS NOT NULL AND uj.foto_profil <> ''
          THEN CONCAT('/users/', uj.user_id, '/avatar?v=', MD5(uj.foto_profil))
          ELSE NULL
        END AS foto_profil_penyedia,
        GREATEST(0, COALESCE(EXTRACT(EPOCH FROM (o.tenggat_pekerjaan - NOW()))::int, 0)) AS detik_tersisa_server,
        (o.tenggat_pekerjaan IS NOT NULL AND o.status_kode NOT IN ('completed', 'rejected', 'cancelled') AND o.tenggat_pekerjaan < NOW()) AS is_terlambat_server
      FROM orders o
      JOIN users up ON up.user_id = o.pelanggan_id
      JOIN users uj ON uj.user_id = o.penyedia_id
      WHERE o.order_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [orderId]);
    if (rows.length === 0) return null;

    const order = rows[0];
    const [proposalsRes, reviewsRes, extensionsRes] = await Promise.all([
      db.query(
        `SELECT proposal_id, pengaju_id, harga_tawaran, deskripsi_ruang_lingkup, tenggat_usulan, status_proposal, dibuat_pada
         FROM order_proposals WHERE order_id = $1 ORDER BY dibuat_pada ASC`,
        [orderId]
      ),
      db.query(
        `SELECT review_id, pemberi_id, penerima_id, rating, rating_kualitas, rating_ketepatan_waktu, komentar, dibuat_pada
         FROM reviews WHERE order_id = $1`,
        [orderId]
      ),
      db.query(
        `SELECT extension_id, pengaju_id, tambahan_jam, alasan, status_persetujuan, dibuat_pada, diputuskan_pada
         FROM order_time_extensions
         WHERE order_id = $1
         ORDER BY dibuat_pada DESC
         LIMIT 1`,
        [orderId]
      ),
    ]);
    const proposals = proposalsRes.rows;
    const reviews = reviewsRes.rows;
    const extensions = extensionsRes.rows;

    return {
      ...order,
      snapshot_gig: {
        judul: order.snapshot_judul,
        harga_awal: order.snapshot_harga,
        ketentuan: order.snapshot_ketentuan,
      },
      kesepakatan: {
        scope: order.ruang_lingkup || order.catatan_kebutuhan,
        harga_final: order.harga_kesepakatan,
        deadline: order.tenggat_pekerjaan,
      },
      proposals,
      reviews,
      active_time_extension: extensions[0] || null,
      deliverable: this._buildDeliverable(order),
      revisi: this._buildRevisi(order),
      is_inquiry: Boolean(order.is_inquiry),
      batas_pembayaran: order.batas_pembayaran || null,
      payment_deadline: order.batas_pembayaran
        ? {
            batas_pembayaran: order.batas_pembayaran,
            detik_tersisa: Number(order.detik_sisa_bayar_server ?? 0),
            sudah_kedaluwarsa: Boolean(order.payment_expired_server),
          }
        : null,
      sla: {
        tenggat: order.tenggat_pekerjaan,
        detik_tersisa: Number(order.detik_tersisa_server ?? 0),
        is_terlambat: Boolean(order.is_terlambat_server),
      },
    };
  }

  async findByUser(userId, { role, status } = {}) {
    const params = [userId];
    const where = ['(o.pelanggan_id = $1 OR o.penyedia_id = $1)'];
    let idx = 2;

    if (role === 'pelanggan') {
      where.push('o.pelanggan_id = $1');
    } else if (role === 'penyedia') {
      where.push('o.penyedia_id = $1');
    }

    if (status) {
      params.push(status);
      const p = '$' + idx++;
      where.push('(LOWER(o.status_kode) = LOWER(' + p + ') OR LOWER(o.status_pesanan) = LOWER(' + p + '))');
    }

    const sql = [
      'SELECT',
      '  o.order_id, o.listing_id, o.pelanggan_id, o.penyedia_id,',
      '  o.snapshot_judul, o.snapshot_harga, o.ruang_lingkup,',
      '  o.catatan_kebutuhan, o.tautan_berkas, o.catatan_penyedia, o.mockup_url,',
      '  o.deliverable_dikirim_pada, o.dikonfirmasi_selesai_pada,',
      '  o.revisi_terpakai, o.batas_revisi, o.catatan_revisi_terakhir, o.revisi_diminta_pada,',
      '  o.is_inquiry, o.batas_pembayaran,',
      '  GREATEST(0, COALESCE(EXTRACT(EPOCH FROM (o.batas_pembayaran - NOW()))::int, 0)) AS detik_sisa_bayar_server,',
      '  (o.status_kode = \'accepted\' AND o.batas_pembayaran IS NOT NULL AND o.batas_pembayaran <= NOW()) AS payment_expired_server,',
      '  o.harga_kesepakatan, o.tenggat_pekerjaan,',
      '  o.status_pesanan, o.status_kode, o.dibuat_pada, o.diubah_pada,',
      '  up.nama AS nama_pelanggan, uj.nama AS nama_penyedia,',
      '  up.terakhir_aktif AS terakhir_aktif_pelanggan, uj.terakhir_aktif AS terakhir_aktif_penyedia,',
      '  CASE WHEN up.foto_profil IS NOT NULL AND up.foto_profil <> \'\' THEN CONCAT(\'/users/\', up.user_id, \'/avatar?v=\', MD5(up.foto_profil)) ELSE NULL END AS foto_profil_pelanggan,',
      '  CASE WHEN uj.foto_profil IS NOT NULL AND uj.foto_profil <> \'\' THEN CONCAT(\'/users/\', uj.user_id, \'/avatar?v=\', MD5(uj.foto_profil)) ELSE NULL END AS foto_profil_penyedia,',
      '  GREATEST(0, COALESCE(EXTRACT(EPOCH FROM (o.tenggat_pekerjaan - NOW()))::int, 0)) AS detik_tersisa_server,',
      '  (o.tenggat_pekerjaan IS NOT NULL AND o.status_kode NOT IN (\'completed\', \'rejected\', \'cancelled\') AND o.tenggat_pekerjaan < NOW()) AS is_terlambat_server,',
      '  p.payment_id, p.status_kode AS payment_status_kode,',
      '  p.status_pembayaran, p.metode_simulasi, p.nominal AS payment_nominal,',
      '  EXISTS (',
      '    SELECT 1 FROM reviews r',
      '    WHERE r.order_id = o.order_id AND r.pemberi_id = o.pelanggan_id',
      '  ) AS sudah_diulas,',
      '  COALESCE(msg_stats.unread_count, 0)::int AS unread_count,',
      '  COALESCE(msg_stats.total_messages, 0)::int AS jumlah_pesan,',
      '  msg_stats.last_message_text AS pesan_terakhir_isi,',
      '  msg_stats.last_message_sender_id AS pesan_terakhir_sender_id,',
      '  msg_stats.last_message_at AS pesan_terakhir_pada',
      'FROM orders o',
      'JOIN users up ON up.user_id = o.pelanggan_id',
      'JOIN users uj ON uj.user_id = o.penyedia_id',
      'LEFT JOIN payments p ON p.order_id = o.order_id',
      'LEFT JOIN chat_read_states crs ON crs.user_id = $1 AND crs.thread_type = \'order\' AND crs.thread_id = o.order_id',
      'LEFT JOIN LATERAL (',
      '  SELECT',
      '    COUNT(*) AS total_messages,',
      '    COUNT(*) FILTER (',
      '      WHERE m.sender_id <> $1',
      '        AND m.dibuat_pada > COALESCE(crs.last_read_at, \'1970-01-01\'::timestamptz)',
      '    ) AS unread_count,',
      '    (ARRAY_AGG(COALESCE(m.isi_pesan, \'Mengirim lampiran\') ORDER BY m.dibuat_pada DESC))[1] AS last_message_text,',
      '    (ARRAY_AGG(m.sender_id ORDER BY m.dibuat_pada DESC))[1] AS last_message_sender_id,',
      '    MAX(m.dibuat_pada) AS last_message_at',
      '  FROM order_messages m',
      '  WHERE m.order_id = o.order_id',
      ') msg_stats ON TRUE',
      'WHERE ' + where.join(' AND '),
      'ORDER BY COALESCE(msg_stats.last_message_at, o.diubah_pada, o.dibuat_pada) DESC;'
    ].join('\n');

    const { rows } = await db.query(sql, params);
    return rows.map((row) => {
      const isProvider = row.penyedia_id === userId;
      const isPaid = row.payment_status_kode === 'success';
      return {
        ...row,
        is_inquiry: Boolean(row.is_inquiry),
        batas_pembayaran: row.batas_pembayaran || null,
        payment_deadline: row.batas_pembayaran
          ? {
              batas_pembayaran: row.batas_pembayaran,
              detik_tersisa: Number(row.detik_sisa_bayar_server ?? 0),
              sudah_kedaluwarsa: Boolean(row.payment_expired_server),
            }
          : null,
        unread_count: Number(row.unread_count || 0),
        revisi: this._buildRevisi(row),
        jumlah_pesan: Number(row.jumlah_pesan || 0),
        pesan_terakhir: row.pesan_terakhir_isi
          ? {
              isi_pesan: row.pesan_terakhir_isi,
              sender_id: row.pesan_terakhir_sender_id,
              dibuat_pada: row.pesan_terakhir_pada,
            }
          : null,
        lawan_transaksi: {
          user_id: isProvider ? row.pelanggan_id : row.penyedia_id,
          nama: isProvider ? row.nama_pelanggan : row.nama_penyedia,
          peran: isProvider ? 'Pelanggan' : 'Penyedia Jasa',
          foto_profil: isProvider ? (row.foto_profil_pelanggan || null) : (row.foto_profil_penyedia || null),
        },
        sla: {
          tenggat: row.tenggat_pekerjaan,
          detik_tersisa: Number(row.detik_tersisa_server ?? 0),
          is_terlambat: Boolean(row.is_terlambat_server),
        },
        payment: row.payment_status_kode
          ? {
              payment_id: row.payment_id,
              status_kode: row.payment_status_kode,
              status_pembayaran: row.status_pembayaran,
              metode_simulasi: row.metode_simulasi,
              nominal: row.payment_nominal ?? row.harga_kesepakatan,
              relasi_order: {
                boleh_lanjut_in_progress: isPaid,
              },
            }
          : null,
        deliverable: this._buildDeliverable(row),
        reviews: row.sudah_diulas ? [{ reviewed: true }] : [],
        sudah_diulas: Boolean(row.sudah_diulas),
      };
    });
  }

  async addProposal({ orderId, pengajuId, hargaTawaran, deskripsiRuangLingkup, tenggatUsulan }) {
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(
        `INSERT INTO order_proposals (order_id, pengaju_id, harga_tawaran, deskripsi_ruang_lingkup, tenggat_usulan, status_proposal)
         VALUES ($1, $2, $3, $4, $5, 'Menunggu')`,
        [orderId, pengajuId, hargaTawaran, deskripsiRuangLingkup, tenggatUsulan || null]
      );
      await client.query(
        `UPDATE orders
         SET ruang_lingkup = $1,
             catatan_kebutuhan = $1,
             harga_kesepakatan = $2,
             tenggat_pekerjaan = COALESCE($3, tenggat_pekerjaan),
             status_pesanan = 'Dalam Negosiasi',
             status_kode = 'negotiating',
             diubah_pada = NOW()
         WHERE order_id = $4`,
        [deskripsiRuangLingkup, hargaTawaran, tenggatUsulan || null, orderId]
      );
      await client.query('COMMIT');
      return this.findById(orderId);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async updateOrderState(orderId, {
    statusPesanan,
    statusKode,
    ruangLingkup,
    hargaKesepakatan,
    tenggatPekerjaan,
    alasanPembatalan,
    markCompletedNow,
    tautanBerkas,
    catatanPenyedia,
    mockupUrl,
    markDeliverableNow,
  }) {
    const sql = `
      UPDATE orders
      SET status_pesanan = $1,
          status_kode = $2,
          ruang_lingkup = COALESCE($3, ruang_lingkup),
          catatan_kebutuhan = COALESCE($3, catatan_kebutuhan),
          harga_kesepakatan = COALESCE($4, harga_kesepakatan),
          tenggat_pekerjaan = COALESCE($5, tenggat_pekerjaan),
          alasan_pembatalan = COALESCE($6, alasan_pembatalan),
          dikonfirmasi_selesai_pada = CASE WHEN $7::boolean THEN NOW() ELSE dikonfirmasi_selesai_pada END,
          tautan_berkas = COALESCE($9, tautan_berkas),
          catatan_penyedia = COALESCE($10, catatan_penyedia),
          mockup_url = COALESCE($11, mockup_url),
          deliverable_dikirim_pada = CASE WHEN $12::boolean THEN NOW() ELSE deliverable_dikirim_pada END,
          batas_pembayaran = CASE WHEN $13::boolean THEN NOW() + INTERVAL '24 hours' ELSE batas_pembayaran END,
          diubah_pada = NOW()
      WHERE order_id = $8;
    `;
    await db.query(sql, [
      statusPesanan,
      statusKode,
      ruangLingkup ?? null,
      hargaKesepakatan ?? null,
      tenggatPekerjaan ?? null,
      alasanPembatalan ?? null,
      Boolean(markCompletedNow),
      orderId,
      tautanBerkas ?? null,
      catatanPenyedia ?? null,
      mockupUrl ?? null,
      Boolean(markDeliverableNow),
      Boolean(statusKode === 'accepted'),
    ]);

    if (statusKode === 'accepted') {
      await db.query(
        `UPDATE order_proposals SET status_proposal = 'Disetujui' WHERE order_id = $1 AND status_proposal = 'Menunggu'`,
        [orderId]
      );
    }
    return this.findById(orderId);
  }

  async findReviewByOrderAndAuthor(orderId, pemberiId) {
    const { rows } = await db.query(
      `SELECT review_id FROM reviews WHERE order_id = $1 AND pemberi_id = $2 LIMIT 1`,
      [orderId, pemberiId]
    );
    return rows[0] || null;
  }

  async createReview({ orderId, pemberiId, penerimaId, rating, ratingKualitas, ratingKetepatanWaktu, komentar }) {
    const sql = `
      INSERT INTO reviews (
        transaksi_tipe, order_id, pemberi_id, penerima_id,
        rating, rating_kualitas, rating_ketepatan_waktu, komentar, status_moderasi
      )
      VALUES ('Order', $1, $2, $3, $4, $5, $6, $7, 'Tampil')
      RETURNING *;
    `;
    const { rows } = await db.query(sql, [
      orderId,
      pemberiId,
      penerimaId,
      rating,
      ratingKualitas || rating,
      ratingKetepatanWaktu || rating,
      komentar || null,
    ]);
    return rows[0];
  }

  async writeAuditLog({ aktorId, aksi, objekId, statusSebelum, statusSesudah }) {
    await db.query(
      `INSERT INTO audit_logs (aktor_id, aksi, objek_tipe, objek_id, status_sebelum, status_sesudah)
       VALUES ($1, $2, 'Orders', $3, $4, $5)`,
      [aktorId, aksi, objekId, statusSebelum, statusSesudah]
    );
  }

  /** Baris pesan -> bentuk API: kolom lampiran_* dilipat jadi objek `lampiran` (atau null). */
  _mapMessage(row) {
    const { lampiran_data, lampiran_nama, lampiran_tipe, lampiran_ukuran, ...rest } = row;
    return {
      ...rest,
      lampiran: lampiran_data
        ? {
            nama: lampiran_nama,
            tipe: lampiran_tipe,
            ukuran: lampiran_ukuran === null ? null : Number(lampiran_ukuran),
            data: lampiran_data,
          }
        : null,
    };
  }

  async findMessagesByOrderId(orderId) {
    const sql = `
      SELECT
        m.message_id,
        m.order_id,
        m.sender_id,
        u.nama AS sender_nama,
        m.isi_pesan,
        m.lampiran_data,
        m.lampiran_nama,
        m.lampiran_tipe,
        m.lampiran_ukuran,
        m.dibuat_pada
      FROM order_messages m
      JOIN users u ON u.user_id = m.sender_id
      WHERE m.order_id = $1
      ORDER BY m.dibuat_pada ASC;
    `;
    const { rows } = await db.query(sql, [orderId]);
    return rows.map((row) => this._mapMessage(row));
  }

  async createMessage({ orderId, senderId, isiPesan, lampiran = null }) {
    const insertSql = `
      INSERT INTO order_messages (
        order_id, sender_id, isi_pesan,
        lampiran_data, lampiran_nama, lampiran_tipe, lampiran_ukuran
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7)
      RETURNING message_id;
    `;
    const { rows } = await db.query(insertSql, [
      orderId,
      senderId,
      isiPesan || null,
      lampiran ? lampiran.data : null,
      lampiran ? lampiran.nama : null,
      lampiran ? lampiran.tipe : null,
      lampiran ? lampiran.ukuran : null,
    ]);

    const detailSql = `
      SELECT
        m.message_id,
        m.order_id,
        m.sender_id,
        u.nama AS sender_nama,
        m.isi_pesan,
        m.lampiran_data,
        m.lampiran_nama,
        m.lampiran_tipe,
        m.lampiran_ukuran,
        m.dibuat_pada
      FROM order_messages m
      JOIN users u ON u.user_id = m.sender_id
      WHERE m.message_id = $1
      LIMIT 1;
    `;
    const detail = await db.query(detailSql, [rows[0].message_id]);
    return this._mapMessage(detail.rows[0]);
  }

  async createTimeExtension({ orderId, pengajuId, tambahanJam, alasan }) {
    await db.query(
      `INSERT INTO order_time_extensions (order_id, pengaju_id, tambahan_jam, alasan, status_persetujuan)
       VALUES ($1, $2, $3, $4, 'pending')`,
      [orderId, pengajuId, tambahanJam, alasan]
    );
    return this.findById(orderId);
  }

  async decideTimeExtension({ orderId, extensionId, tambahanJam, disetujui }) {
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(
        `UPDATE order_time_extensions
         SET status_persetujuan = $1,
             diputuskan_pada = NOW()
         WHERE extension_id = $2`,
        [disetujui ? 'approved' : 'rejected', extensionId]
      );

      if (disetujui) {
        await client.query(
          `UPDATE orders
           SET tenggat_pekerjaan = COALESCE(tenggat_pekerjaan, NOW()) + ($1 * INTERVAL '1 hour'),
               diubah_pada = NOW()
           WHERE order_id = $2`,
          [tambahanJam, orderId]
        );
      }

      await client.query('COMMIT');
      return this.findById(orderId);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }
}

module.exports = new OrdersRepository();