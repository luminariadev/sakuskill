const db = require('../../config/database');

class AuthRepository {
  async findByEmail(email) {
    const sql = `
      SELECT user_id, nama, email, kata_sandi_hash, peran, status_verifikasi, deskripsi_profil, foto_profil, saldo_dompet, kategori_pengguna, nim, jurusan, asal_kampus, dibuat_pada, email_terverifikasi
      FROM users
      WHERE LOWER(email) = LOWER($1)
      LIMIT 1;
    `;
    const { rows } = await db.query(sql, [email]);
    return rows[0] || null;
  }

  async createUser({
    nama,
    email,
    kataSandiHash,
    peran,
    deskripsiProfil,
    kategoriPengguna,
    nim,
    jurusan,
    asalKampus,
    emailTerverifikasi = true,
  }) {
    const cleanCategory = kategoriPengguna === 'Umum' ? 'Umum' : 'Mahasiswa';
    const sql = `
      INSERT INTO users (nama, email, kata_sandi_hash, peran, deskripsi_profil, saldo_dompet, kategori_pengguna, nim, jurusan, asal_kampus, email_terverifikasi)
      VALUES ($1, $2, $3, $4, $5, 100000.00, $6, $7, $8, $9, $10)
      RETURNING user_id, nama, email, peran, status_verifikasi, deskripsi_profil, foto_profil, saldo_dompet, kategori_pengguna, nim, jurusan, asal_kampus, dibuat_pada, email_terverifikasi;
    `;
    const { rows } = await db.query(sql, [
      nama,
      email,
      kataSandiHash,
      peran || 'Penyedia Jasa',
      deskripsiProfil || null,
      cleanCategory,
      cleanCategory === 'Mahasiswa' ? (nim || null) : null,
      cleanCategory === 'Mahasiswa' ? (jurusan || null) : null,
      cleanCategory === 'Mahasiswa' ? (asalKampus || null) : null,
      emailTerverifikasi,
    ]);
    const created = rows[0];
    if (created) {
      await db.query(
        `INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
         VALUES ($1, 'welcome_bonus', $2, 'Saldo Awal Uji Coba SakuSkill', $3, $4)
         ON CONFLICT (referensi) DO NOTHING`,
        [
          created.user_id,
          Number(created.saldo_dompet ?? 100000),
          'Saldo uji coba Rp 100.000 otomatis untuk mencoba pemesanan & escrow.',
          `WELCOME-${created.user_id}`,
        ]
      );
    }
    return created;
  }

  /** Simpan kode baru (kode lama hangus); percobaan direset ke 0. */
  async saveVerificationCode({ userId, kodeHash, berlakuSampai }) {
    await db.query(
      `INSERT INTO email_verification_codes (user_id, kode_hash, berlaku_sampai, percobaan, dikirim_pada)
       VALUES ($1, $2, $3, 0, NOW())
       ON CONFLICT (user_id) DO UPDATE
       SET kode_hash = EXCLUDED.kode_hash,
           berlaku_sampai = EXCLUDED.berlaku_sampai,
           percobaan = 0,
           dikirim_pada = NOW()`,
      [userId, kodeHash, berlakuSampai]
    );
  }

  async findVerificationCode(userId) {
    const { rows } = await db.query(
      `SELECT kode_hash, berlaku_sampai, percobaan, dikirim_pada,
              GREATEST(0, CEIL(EXTRACT(EPOCH FROM (dikirim_pada + INTERVAL '60 seconds' - NOW()))))::int AS jeda_tersisa,
              (berlaku_sampai < NOW()) AS kedaluwarsa
       FROM email_verification_codes WHERE user_id = $1`,
      [userId]
    );
    return rows[0] || null;
  }

  async incrementVerificationAttempts(userId) {
    const { rows } = await db.query(
      `UPDATE email_verification_codes SET percobaan = percobaan + 1
       WHERE user_id = $1 RETURNING percobaan`,
      [userId]
    );
    return rows[0]?.percobaan ?? 0;
  }

  async deleteVerificationCode(userId) {
    await db.query('DELETE FROM email_verification_codes WHERE user_id = $1', [userId]);
  }

  async markEmailVerified(userId) {
    const { rows } = await db.query(
      `UPDATE users SET email_terverifikasi = TRUE WHERE user_id = $1
       RETURNING user_id, nama, email, peran, status_verifikasi, deskripsi_profil, foto_profil, saldo_dompet, kategori_pengguna, nim, jurusan, asal_kampus, dibuat_pada, email_terverifikasi`,
      [userId]
    );
    return rows[0] || null;
  }

  async revokeToken({ jti, userId, expiresAt }) {
    const sql = `
      INSERT INTO revoked_tokens (jti, user_id, expires_at)
      VALUES ($1, $2, $3)
      ON CONFLICT (jti) DO NOTHING;
    `;
    await db.query(sql, [jti, userId, expiresAt]);
  }

  async writeAuditLog({ aktorId, aksi, objekTipe, objekId, statusSebelum, statusSesudah }) {
    const sql = `
      INSERT INTO audit_logs (aktor_id, aksi, objek_tipe, objek_id, status_sebelum, status_sesudah)
      VALUES ($1, $2, $3, $4, $5, $6);
    `;
    await db.query(sql, [aktorId, aksi, objekTipe, objekId, statusSebelum, statusSesudah]);
  }
}

module.exports = new AuthRepository();
