# Kontrak API: Verifikasi Email (kode OTP)

> Untuk: Anggota 5 (backend). Dari: Frontend (Anggota 3). Branch FE: `feat/fe-mvp`.
> FE sudah memakai kontrak ini. Selama backend belum siap, alur daftar dan login tetap
> berjalan seperti sekarang: FE hanya membuka layar verifikasi bila server memintanya.

## Alur
1. Pengguna daftar → server membuat akun dengan email **belum terverifikasi**, lalu mengirim **kode 6 digit** ke email itu. Kode berlaku **10 menit**.
2. Aplikasi membuka layar "Verifikasi Email" → pengguna memasukkan kode → server memverifikasi lalu mengembalikan token login.
3. Login dengan email yang belum terverifikasi → server menolak dengan **403 `EMAIL_NOT_VERIFIED`** dan mengirim kode baru → aplikasi membuka layar yang sama.

## Database (migrasi baru, mis. `010_verifikasi_email.sql`)

```sql
ALTER TABLE users ADD COLUMN IF NOT EXISTS email_terverifikasi BOOLEAN NOT NULL DEFAULT FALSE;
-- Akun lama dianggap sudah terverifikasi supaya tidak terkunci:
UPDATE users SET email_terverifikasi = TRUE WHERE dibuat_pada < NOW();

CREATE TABLE IF NOT EXISTS email_verification_codes (
    user_id     UUID PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE,
    kode_hash   TEXT NOT NULL,            -- bcrypt/sha256 dari kode, JANGAN simpan kode polos
    berlaku_sampai TIMESTAMPTZ NOT NULL,
    percobaan   INT NOT NULL DEFAULT 0,   -- salah > 5 kali → kode hangus
    dikirim_pada TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
```

## Endpoint

### `POST /auth/register` (diubah)
Body tetap. Respons **201**, **tanpa token**:

```json
{
  "success": true,
  "message": "Akun dibuat. Kode verifikasi dikirim ke email Anda.",
  "data": {
    "perlu_verifikasi_email": true,
    "email": "budi@mahasiswa.ac.id",
    "kirim_ulang_dalam_detik": 60
  }
}
```

### `POST /auth/email/verify`
Body: `{ "email": "...", "kode": "123456" }`

- **200**: bentuk respons sama dengan login: `data: { user: {..., email_terverifikasi: true}, token }`.
- **400 `KODE_SALAH`**: `error.details` boleh berisi `sisa_percobaan`.
- **400 `KODE_KEDALUWARSA`**: kode lewat 10 menit atau sudah dipakai 5 kali.
- **409 `EMAIL_SUDAH_TERVERIFIKASI`**.
- **404**: email tidak terdaftar. Boleh disamarkan jadi `KODE_SALAH` supaya email terdaftar tidak bisa ditebak.

### `POST /auth/email/resend`
Body: `{ "email": "..." }`

- **200**: `data: { kirim_ulang_dalam_detik: 60 }`.
- **429 `TERLALU_CEPAT`**: diminta kurang dari 60 detik sejak kiriman terakhir. `error.details[0].kirim_ulang_dalam_detik` berisi sisa detik.
- Selalu balas 200 untuk email yang tidak terdaftar, supaya email terdaftar tidak bisa ditebak.

### `POST /auth/login` (diubah)
Bila kata sandi benar tetapi `email_terverifikasi = false`:
- Kirim kode baru (kecuali kode yang masih berlaku dikirim < 60 detik lalu).
- Respons **403**: `error.code = "EMAIL_NOT_VERIFIED"`, `error.message = "Email belum diverifikasi. Kode baru telah dikirim."`.
- Urutan cek: kata sandi dulu, baru status email. Dengan begitu 403 tidak membocorkan email yang terdaftar.

## Pengiriman email
- Pakai layanan email transaksional (mis. Resend, Brevo, atau SMTP Gmail App Password). **API key hanya di environment server** (`EMAIL_API_KEY`, `EMAIL_FROM`) di Vercel/`.env`, tidak pernah di repo atau aplikasi.
- Subjek: `Kode verifikasi SakuSkill: 123456`.
- Isi singkat: kode, masa berlaku 10 menit, dan "abaikan bila Anda tidak mendaftar".
- Untuk pengembangan lokal tanpa layanan email: cetak kode ke log server (`[DEV] kode verifikasi budi@…: 123456`), **hanya bila `NODE_ENV !== 'production'`**.

## Keamanan
- Kode 6 digit dari `crypto.randomInt(0, 1_000_000)` (bukan `Math.random`), disimpan dalam bentuk hash.
- Maksimal 5 percobaan per kode. Endpoint verify dan resend masuk `authRateLimiter`.
- Kode lama hangus saat kode baru dikirim.

## Status backend (sudah diimplementasikan)
Tanpa layanan berbayar maupun pihak ketiga. Migrasi bernomor **015** (bukan 010) dan
kolom `users.email_terverifikasi` berdefault `TRUE` agar akun lama, seed admin, dan skrip
uji tidak terkunci; pendaftaran lewat API mengisi `FALSE` hanya saat fitur aktif.

Fitur dikendalikan env, **nonaktif secara bawaan** (perilaku lama: register langsung memberi token):
- `EMAIL_VERIFICATION_ENABLED=true` menyalakan fitur.
- Tanpa `SMTP_HOST` (lokal/dev): kode dicetak ke log server `[DEV] kode verifikasi …`.
  Di `NODE_ENV=production` tanpa SMTP, fitur otomatis tetap nonaktif supaya pengguna tidak terkunci.
- Dengan `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS`, `EMAIL_FROM`:
  email dikirim lewat SMTP milik Anda sendiri (mis. SMTP kampus / Gmail App Password).
  Perlu `npm i nodemailer` di `backend/` (sengaja tidak jadi dependensi wajib).

Uji: `npm run test:email` (pengecekan alur penuh, 429, 409, 5 kali salah, fitur nonaktif).

## Checklist backend
- [x] Migrasi (015) di lokal; di Neon otomatis lewat build Vercel
- [x] Register: tidak mengirim token, mengirim kode
- [x] `POST /auth/email/verify`
- [x] `POST /auth/email/resend` + batas 60 detik
- [x] Login menolak email belum terverifikasi (403 `EMAIL_NOT_VERIFIED`) dan mengirim kode
- [ ] Layanan email + env di Vercel (opsional; butuh SMTP)
- [x] Mode dev: kode dicetak ke log
