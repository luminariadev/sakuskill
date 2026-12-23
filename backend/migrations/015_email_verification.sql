-- 015: Verifikasi email dengan kode 6 digit (docs/KONTRAK_VERIFIKASI_EMAIL.md).
-- Default kolom TRUE agar akun lama dan jalur pembuatan akun lain (seed admin,
-- skrip uji) tidak terkunci. Pendaftaran lewat API mengisi FALSE secara
-- eksplisit hanya saat EMAIL_VERIFICATION_ENABLED=true.
BEGIN;

ALTER TABLE users ADD COLUMN IF NOT EXISTS email_terverifikasi BOOLEAN NOT NULL DEFAULT TRUE;

CREATE TABLE IF NOT EXISTS email_verification_codes (
    user_id        UUID PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE,
    kode_hash      TEXT NOT NULL,
    berlaku_sampai TIMESTAMPTZ NOT NULL,
    percobaan      INT NOT NULL DEFAULT 0,
    dikirim_pada   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMIT;
