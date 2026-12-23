const db = require('../../config/database');

class BarterRepository {
  async findGigById(listingId) {
    const { rows } = await db.query(
      `SELECT listing_id, penyedia_id, judul, deskripsi, tipe_penawaran, status
       FROM service_listings WHERE listing_id = $1 LIMIT 1`,
      [listingId]
    );
    return rows[0] || null;
  }

  async createBarter({
    listingId,
    listingPengajuId,
    pengajuId,
    penerimaId,
    deskripsiJasaPengaju,
    deskripsiJasaPenerima,
    tenggatPekerjaan,
  }) {
    const sql = `
      INSERT INTO barter_agreements (
        listing_id, listing_pengaju_id, pengaju_id, penerima_id,
        deskripsi_jasa_pengaju, deskripsi_jasa_penerima, tenggat_pekerjaan,
        setuju_pengaju, setuju_penerima,
        konfirmasi_selesai_pengaju, konfirmasi_selesai_penerima,
        status, status_kode
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, TRUE, FALSE, FALSE, FALSE, 'Diajukan', 'requested')
      RETURNING barter_id;
    `;
    const { rows } = await db.query(sql, [
      listingId,
      listingPengajuId || null,
      pengajuId,
      penerimaId,
      deskripsiJasaPengaju,
      deskripsiJasaPenerima,
      tenggatPekerjaan,
    ]);
    return this.findById(rows[0].barter_id, pengajuId);
  }

  async findById(barterId, viewerUserId = null) {
    const sql = `
      SELECT
        b.*,
        u1.nama AS nama_pengaju,
        u2.nama AS nama_penerima,
        CASE WHEN u1.foto_profil IS NOT NULL AND u1.foto_profil <> '' THEN CONCAT('/users/', u1.user_id, '/avatar?v=', MD5(u1.foto_profil)) ELSE NULL END AS foto_profil_pengaju,
        CASE WHEN u2.foto_profil IS NOT NULL AND u2.foto_profil <> '' THEN CONCAT('/users/', u2.user_id, '/avatar?v=', MD5(u2.foto_profil)) ELSE NULL END AS foto_profil_penerima,
        sl1.judul AS judul_gig_penerima,
        sl2.judul AS judul_gig_pengaju
      FROM barter_agreements b
      JOIN users u1 ON u1.user_id = b.pengaju_id
      JOIN users u2 ON u2.user_id = b.penerima_id
      LEFT JOIN service_listings sl1 ON sl1.listing_id = b.listing_id
      LEFT JOIN service_listings sl2 ON sl2.listing_id = b.listing_pengaju_id
      WHERE b.barter_id = $1 LIMIT 1;
    `;
    const { rows } = await db.query(sql, [barterId]);
    if (rows.length === 0) return null;

    const barter = rows[0];
    const [confirmRes, reviewRes] = await Promise.all([
      db.query(
        `SELECT confirmation_id, user_id, peran_dalam_barter, catatan, tautan_berkas, status_konfirmasi, dikonfirmasi_pada
         FROM barter_confirmations WHERE barter_id = $1 ORDER BY dikonfirmasi_pada ASC`,
        [barterId]
      ),
      viewerUserId
        ? db.query(
            `SELECT review_id, rating, komentar, dibuat_pada
             FROM reviews WHERE barter_id = $1 AND pemberi_id = $2 LIMIT 1`,
            [barterId, viewerUserId]
          )
        : Promise.resolve({ rows: [] }),
    ]);

    const confirmations = confirmRes.rows;
    const myReview = reviewRes.rows[0] || null;
    const pengajuConf = confirmations.find((c) => c.user_id === barter.pengaju_id);
    const penerimaConf = confirmations.find((c) => c.user_id === barter.penerima_id);

    return {
      ...barter,
      tautan_berkas_pengaju: pengajuConf?.tautan_berkas || null,
      tautan_berkas_penerima: penerimaConf?.tautan_berkas || null,
      catatan_konfirmasi_pengaju: pengajuConf?.catatan || null,
      catatan_konfirmasi_penerima: penerimaConf?.catatan || null,
      sudah_diulas: Boolean(myReview),
      rating_saya: myReview?.rating || null,
      ulasan_saya: myReview,
      persetujuan_kedua_pihak: {
        setuju_pengaju: barter.setuju_pengaju,
        setuju_penerima: barter.setuju_penerima,
        siap_in_progress: Boolean(barter.setuju_pengaju && barter.setuju_penerima),
      },
      konfirmasi_penyelesaian: {
        pengaju_konfirmasi: barter.konfirmasi_selesai_pengaju,
        penerima_konfirmasi: barter.konfirmasi_selesai_penerima,
        waktu_konfirmasi_pengaju: barter.waktu_konfirmasi_pengaju,
        waktu_konfirmasi_penerima: barter.waktu_konfirmasi_penerima,
        keduanya_selesai: Boolean(barter.konfirmasi_selesai_pengaju && barter.konfirmasi_selesai_penerima),
        riwayat_konfirmasi: confirmations,
      },
    };
  }

  async findByUser(userId) {
    const sql = `
      SELECT
        b.barter_id, b.listing_id, b.listing_pengaju_id, b.pengaju_id, b.penerima_id,
        b.deskripsi_jasa_pengaju, b.deskripsi_jasa_penerima, b.tenggat_pekerjaan,
        b.setuju_pengaju, b.setuju_penerima,
        b.konfirmasi_selesai_pengaju, b.konfirmasi_selesai_penerima,
        b.status, b.status_kode, b.dibuat_pada, b.diubah_pada,
        u1.nama AS nama_pengaju, u2.nama AS nama_penerima,
        CASE WHEN u1.foto_profil IS NOT NULL AND u1.foto_profil <> '' THEN CONCAT('/users/', u1.user_id, '/avatar?v=', MD5(u1.foto_profil)) ELSE NULL END AS foto_profil_pengaju,
        CASE WHEN u2.foto_profil IS NOT NULL AND u2.foto_profil <> '' THEN CONCAT('/users/', u2.user_id, '/avatar?v=', MD5(u2.foto_profil)) ELSE NULL END AS foto_profil_penerima,
        rev.rating AS rating_saya,
        (rev.review_id IS NOT NULL) AS sudah_diulas,
        (SELECT c1.tautan_berkas FROM barter_confirmations c1 WHERE c1.barter_id = b.barter_id AND c1.user_id = b.pengaju_id LIMIT 1) AS tautan_berkas_pengaju,
        (SELECT c2.tautan_berkas FROM barter_confirmations c2 WHERE c2.barter_id = b.barter_id AND c2.user_id = b.penerima_id LIMIT 1) AS tautan_berkas_penerima,
        COALESCE(msg_stats.unread_count, 0)::int AS unread_count,
        COALESCE(msg_stats.total_messages, 0)::int AS jumlah_pesan,
        msg_stats.last_message_text AS pesan_terakhir_isi,
        msg_stats.last_message_sender_id AS pesan_terakhir_sender_id,
        msg_stats.last_message_at AS pesan_terakhir_pada
      FROM barter_agreements b
      JOIN users u1 ON u1.user_id = b.pengaju_id
      JOIN users u2 ON u2.user_id = b.penerima_id
      LEFT JOIN reviews rev ON rev.barter_id = b.barter_id AND rev.pemberi_id = $1
      LEFT JOIN chat_read_states crs ON crs.user_id = $1 AND crs.thread_type = 'barter' AND crs.thread_id = b.barter_id
      LEFT JOIN LATERAL (
        SELECT
          COUNT(*) AS total_messages,
          COUNT(*) FILTER (
            WHERE m.sender_id <> $1
              AND m.dibuat_pada > COALESCE(crs.last_read_at, '1970-01-01'::timestamptz)
          ) AS unread_count,
          (ARRAY_AGG(m.isi_pesan ORDER BY m.dibuat_pada DESC))[1] AS last_message_text,
          (ARRAY_AGG(m.sender_id ORDER BY m.dibuat_pada DESC))[1] AS last_message_sender_id,
          MAX(m.dibuat_pada) AS last_message_at
        FROM barter_messages m
        WHERE m.barter_id = b.barter_id
      ) msg_stats ON TRUE
      WHERE b.pengaju_id = $1 OR b.penerima_id = $1
      ORDER BY COALESCE(msg_stats.last_message_at, b.diubah_pada, b.dibuat_pada) DESC;
    `;
    const { rows } = await db.query(sql, [userId]);
    return rows.map((row) => ({
      ...row,
      sudah_diulas: Boolean(row.sudah_diulas),
      rating_saya: row.rating_saya ? Number(row.rating_saya) : null,
      unread_count: Number(row.unread_count || 0),
      jumlah_pesan: Number(row.jumlah_pesan || 0),
      pesan_terakhir: row.pesan_terakhir_isi
        ? {
            isi_pesan: row.pesan_terakhir_isi,
            sender_id: row.pesan_terakhir_sender_id,
            dibuat_pada: row.pesan_terakhir_pada,
          }
        : null,
    }));
  }

  async updateTerms(barterId, { deskripsiJasaPengaju, deskripsiJasaPenerima, tenggatPekerjaan, setujuPengaju, setujuPenerima }) {
    const sql = `
      UPDATE barter_agreements
      SET deskripsi_jasa_pengaju = COALESCE($1, deskripsi_jasa_pengaju),
          deskripsi_jasa_penerima = COALESCE($2, deskripsi_jasa_penerima),
          tenggat_pekerjaan = COALESCE($3, tenggat_pekerjaan),
          setuju_pengaju = $4,
          setuju_penerima = $5,
          status = 'Dalam Negosiasi',
          status_kode = 'negotiating',
          diubah_pada = NOW()
      WHERE barter_id = $6;
    `;
    await db.query(sql, [
      deskripsiJasaPengaju ?? null,
      deskripsiJasaPenerima ?? null,
      tenggatPekerjaan ?? null,
      setujuPengaju,
      setujuPenerima,
      barterId,
    ]);
    return this.findById(barterId);
  }

  async updateBarterState(barterId, {
    status,
    statusKode,
    setujuPengaju,
    setujuPenerima,
    alasanPembatalan,
  }) {
    const sql = `
      UPDATE barter_agreements
      SET status = $1,
          status_kode = $2,
          setuju_pengaju = COALESCE($3, setuju_pengaju),
          setuju_penerima = COALESCE($4, setuju_penerima),
          alasan_pembatalan = COALESCE($5, alasan_pembatalan),
          diubah_pada = NOW()
      WHERE barter_id = $6;
    `;
    await db.query(sql, [
      status,
      statusKode,
      setujuPengaju ?? null,
      setujuPenerima ?? null,
      alasanPembatalan ?? null,
      barterId,
    ]);
    return this.findById(barterId);
  }

  async recordPartyCompletion({ barterId, userId, isInitiator, catatan, tautanBerkas }) {
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      const peranLabel = isInitiator ? 'Pengaju' : 'Penerima';

      await client.query(
        `INSERT INTO barter_confirmations (barter_id, user_id, peran_dalam_barter, catatan, tautan_berkas, status_konfirmasi, dikonfirmasi_pada)
         VALUES ($1, $2, $3, $4, $5, TRUE, NOW())
         ON CONFLICT (barter_id, user_id)
         DO UPDATE SET
           catatan = COALESCE(NULLIF(EXCLUDED.catatan, ''), barter_confirmations.catatan),
           tautan_berkas = COALESCE(EXCLUDED.tautan_berkas, barter_confirmations.tautan_berkas),
           status_konfirmasi = TRUE,
           dikonfirmasi_pada = NOW()`,
        [barterId, userId, peranLabel, catatan || null, tautanBerkas || null]
      );

      if (isInitiator) {
        await client.query(
          `UPDATE barter_agreements
           SET konfirmasi_selesai_pengaju = TRUE, waktu_konfirmasi_pengaju = NOW(), diubah_pada = NOW()
           WHERE barter_id = $1`,
          [barterId]
        );
      } else {
        await client.query(
          `UPDATE barter_agreements
           SET konfirmasi_selesai_penerima = TRUE, waktu_konfirmasi_penerima = NOW(), diubah_pada = NOW()
           WHERE barter_id = $1`,
          [barterId]
        );
      }

      const { rows } = await client.query(
        `SELECT konfirmasi_selesai_pengaju, konfirmasi_selesai_penerima FROM barter_agreements WHERE barter_id = $1`,
        [barterId]
      );
      const bothConfirmed = Boolean(
        rows[0].konfirmasi_selesai_pengaju && rows[0].konfirmasi_selesai_penerima
      );

      // Kerjaan #9: Jangan tandai selesai (completed) sebelum KEDUANYA konfirmasi!
      const nextStatusKode = bothConfirmed ? 'completed' : 'completion_requested';
      const nextStatusLabel = bothConfirmed ? 'Selesai' : 'Menunggu Konfirmasi';

      await client.query(
        `UPDATE barter_agreements SET status = $1, status_kode = $2, diubah_pada = NOW() WHERE barter_id = $3`,
        [nextStatusLabel, nextStatusKode, barterId]
      );

      await client.query('COMMIT');
      return this.findById(barterId, userId);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async findReviewByBarterAndAuthor(barterId, pemberiId) {
    const { rows } = await db.query(
      `SELECT review_id FROM reviews WHERE barter_id = $1 AND pemberi_id = $2 LIMIT 1`,
      [barterId, pemberiId]
    );
    return rows[0] || null;
  }

  async createBarterReview({ barterId, pemberiId, penerimaId, rating, ratingKualitas, ratingKetepatanWaktu, komentar }) {
    const sql = `
      INSERT INTO reviews (
        transaksi_tipe, barter_id, pemberi_id, penerima_id,
        rating, rating_kualitas, rating_ketepatan_waktu, komentar, status_moderasi
      )
      VALUES ('Barter', $1, $2, $3, $4, $5, $6, $7, 'Tampil')
      RETURNING *;
    `;
    const { rows } = await db.query(sql, [
      barterId,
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
       VALUES ($1, $2, 'BarterAgreements', $3, $4, $5)`,
      [aktorId, aksi, objekId, statusSebelum, statusSesudah]
    );
  }

  async ensureMessagesTable() {
    if (this._messagesTableReady) return;
    await db.query(`
      CREATE TABLE IF NOT EXISTS barter_messages (
        message_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
        barter_id UUID NOT NULL REFERENCES barter_agreements(barter_id) ON DELETE CASCADE,
        sender_id UUID NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
        isi_pesan TEXT NOT NULL,
        dibuat_pada TIMESTAMPTZ NOT NULL DEFAULT NOW()
      )
    `);
    this._messagesTableReady = true;
  }

  async listMessages(barterId) {
    await this.ensureMessagesTable();
    const { rows } = await db.query(
      `SELECT m.message_id, m.barter_id, m.sender_id, m.isi_pesan, m.dibuat_pada,
              u.nama AS nama_pengirim
       FROM barter_messages m
       JOIN users u ON u.user_id = m.sender_id
       WHERE m.barter_id = $1
       ORDER BY m.dibuat_pada ASC`,
      [barterId]
    );
    return rows;
  }

  async createMessage({ barterId, senderId, isiPesan }) {
    await this.ensureMessagesTable();
    const { rows } = await db.query(
      `INSERT INTO barter_messages (barter_id, sender_id, isi_pesan)
       VALUES ($1, $2, $3)
       RETURNING *`,
      [barterId, senderId, isiPesan]
    );
    return rows[0];
  }
}

module.exports = new BarterRepository();