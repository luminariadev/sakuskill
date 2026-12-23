const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const crypto = require('crypto');
const env = require('../../config/env');
const authRepository = require('./auth.repository');
const AppError = require('../../utils/AppError');
const { sendVerificationCode, verificationEnabled } = require('../../utils/mailer');

const CODE_TTL_MS = 10 * 60 * 1000;
const RESEND_COOLDOWN_SECONDS = 60;
const MAX_CODE_ATTEMPTS = 5;

class AuthService {
  hashCode(userId, kode) {
    return crypto
      .createHmac('sha256', env.jwt.secret)
      .update(`${userId}:${kode}`)
      .digest('hex');
  }

  /** Buat kode baru (kode lama hangus) dan kirim; mengembalikan jeda kirim ulang. */
  async issueVerificationCode(user) {
    const kode = String(crypto.randomInt(0, 1_000_000)).padStart(6, '0');
    await authRepository.saveVerificationCode({
      userId: user.user_id,
      kodeHash: this.hashCode(user.user_id, kode),
      berlakuSampai: new Date(Date.now() + CODE_TTL_MS),
    });
    await sendVerificationCode(user.email, kode);
    return RESEND_COOLDOWN_SECONDS;
  }

  async verifyEmail({ email, kode }) {
    const user = await authRepository.findByEmail(email);
    // Email tidak terdaftar disamarkan sebagai kode salah.
    if (!user) {
      throw new AppError('Kode verifikasi salah.', 400, 'KODE_SALAH');
    }
    if (user.email_terverifikasi) {
      throw new AppError('Email sudah terverifikasi. Silakan masuk.', 409, 'EMAIL_SUDAH_TERVERIFIKASI');
    }
    const row = await authRepository.findVerificationCode(user.user_id);
    if (!row || row.kedaluwarsa || row.percobaan >= MAX_CODE_ATTEMPTS) {
      throw new AppError(
        'Kode verifikasi sudah kedaluwarsa. Minta kode baru.',
        400,
        'KODE_KEDALUWARSA'
      );
    }

    const expected = Buffer.from(row.kode_hash, 'hex');
    const actual = Buffer.from(this.hashCode(user.user_id, kode), 'hex');
    const match = expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
    if (!match) {
      const used = await authRepository.incrementVerificationAttempts(user.user_id);
      const sisa = Math.max(0, MAX_CODE_ATTEMPTS - used);
      throw new AppError('Kode verifikasi salah.', 400, 'KODE_SALAH', [{ sisa_percobaan: sisa }]);
    }

    const verified = await authRepository.markEmailVerified(user.user_id);
    await authRepository.deleteVerificationCode(user.user_id);
    await authRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'EMAIL_VERIFIED',
      objekTipe: 'Users',
      objekId: user.user_id,
      statusSebelum: 'email_belum_terverifikasi',
      statusSesudah: 'email_terverifikasi',
    });
    const { token } = this.generateToken(verified);
    return { user: this.formatUserWithCapabilities(verified), token };
  }

  async resendEmailCode(email) {
    const user = await authRepository.findByEmail(email);
    // Selalu 200 untuk email tak dikenal / sudah terverifikasi (tidak bocorkan akun).
    if (!user || user.email_terverifikasi) {
      return { kirim_ulang_dalam_detik: RESEND_COOLDOWN_SECONDS };
    }
    const row = await authRepository.findVerificationCode(user.user_id);
    if (row && row.jeda_tersisa > 0) {
      throw new AppError(
        'Kode baru bisa diminta sebentar lagi.',
        429,
        'TERLALU_CEPAT',
        [{ kirim_ulang_dalam_detik: row.jeda_tersisa }]
      );
    }
    const wait = await this.issueVerificationCode(user);
    return { kirim_ulang_dalam_detik: wait };
  }

  formatUserWithCapabilities(user) {
    return {
      user_id: user.user_id,
      nama: user.nama,
      email: user.email,
      peran: user.peran,
      status_verifikasi: user.status_verifikasi,
      deskripsi_profil: user.deskripsi_profil,
      foto_profil: user.foto_profil || null,
      foto_url: user.foto_profil || null,
      saldo_dompet: Number(user.saldo_dompet ?? 100000),
      kategori_pengguna: user.kategori_pengguna || 'Mahasiswa',
      nim: user.nim || null,
      jurusan: user.jurusan || null,
      asal_kampus: user.asal_kampus || null,
      dibuat_pada: user.dibuat_pada,
      email_terverifikasi: user.email_terverifikasi !== false,
      capabilities: {
        can_buy_services: true,
        can_publish_gigs: true,
        is_admin: user.peran === 'Administrator',
      },
    };
  }

  generateToken(user) {
    const jti = crypto.randomUUID();
    const payload = {
      sub: user.user_id,
      email: user.email,
      peran: user.peran,
      jti,
    };
    const token = jwt.sign(payload, env.jwt.secret, {
      expiresIn: env.jwt.expiresIn,
    });
    return { token, jti };
  }

  async register(payload) {
    const existingUser = await authRepository.findByEmail(payload.email);
    if (existingUser) {
      throw new AppError(
        'Alamat email sudah terdaftar. Silakan gunakan email lain atau login.',
        409,
        'EMAIL_ALREADY_EXISTS'
      );
    }

    // Hash kata sandi dengan bcrypt (NFR-05: dilarang menyimpan plaintext)
    const kataSandiHash = await bcrypt.hash(payload.kata_sandi, 10);

    const needsVerification = verificationEnabled();
    const newUser = await authRepository.createUser({
      emailTerverifikasi: !needsVerification,
      nama: payload.nama,
      email: payload.email,
      kataSandiHash,
      peran: payload.peran || 'Penyedia Jasa',
      deskripsiProfil: payload.deskripsi_profil,
      kategoriPengguna: payload.kategori_pengguna,
      nim: payload.nim,
      jurusan: payload.jurusan,
      asalKampus: payload.asal_kampus,
    });

    await authRepository.writeAuditLog({
      aktorId: newUser.user_id,
      aksi: 'REGISTER_ACCOUNT',
      objekTipe: 'Users',
      objekId: newUser.user_id,
      statusSebelum: null,
      statusSesudah: newUser.status_verifikasi,
    });

    if (needsVerification) {
      // Tanpa token: pengguna harus memasukkan kode dari email dulu.
      const wait = await this.issueVerificationCode(newUser);
      return {
        perlu_verifikasi_email: true,
        email: newUser.email,
        kirim_ulang_dalam_detik: wait,
      };
    }

    const { token } = this.generateToken(newUser);

    return {
      user: this.formatUserWithCapabilities(newUser),
      token,
    };
  }

  async login({ email, kata_sandi }) {
    const user = await authRepository.findByEmail(email);

    // FR-05: Tolak login tanpa mengungkapkan apakah email atau kata sandi yang salah
    if (!user) {
      throw new AppError(
        'Email atau kata sandi yang Anda masukkan tidak valid.',
        401,
        'INVALID_CREDENTIALS'
      );
    }

    const isPasswordValid = await bcrypt.compare(kata_sandi, user.kata_sandi_hash);
    if (!isPasswordValid) {
      throw new AppError(
        'Email atau kata sandi yang Anda masukkan tidak valid.',
        401,
        'INVALID_CREDENTIALS'
      );
    }

    // Urutan: kata sandi dulu, baru status email (tidak membocorkan akun).
    if (verificationEnabled() && user.email_terverifikasi === false) {
      const row = await authRepository.findVerificationCode(user.user_id);
      if (!row || row.kedaluwarsa || row.jeda_tersisa <= 0) {
        await this.issueVerificationCode(user);
      }
      throw new AppError(
        'Email belum diverifikasi. Kode baru telah dikirim.',
        403,
        'EMAIL_NOT_VERIFIED'
      );
    }

    const { token } = this.generateToken(user);

    return {
      user: this.formatUserWithCapabilities(user),
      token,
    };
  }

  async logout(userContext) {
    const expiresAt = userContext.exp
      ? new Date(userContext.exp * 1000)
      : new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);

    await authRepository.revokeToken({
      jti: userContext.jti,
      userId: userContext.user_id,
      expiresAt,
    });
  }
}

module.exports = new AuthService();
