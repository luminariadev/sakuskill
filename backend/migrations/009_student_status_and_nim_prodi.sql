-- Migrasi 009: Dukungan kategori pengguna (Mahasiswa / Umum) beserta NIM, Jurusan, dan Asal Kampus opsional

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS kategori_pengguna VARCHAR(30) NOT NULL DEFAULT 'Mahasiswa',
  ADD COLUMN IF NOT EXISTS nim VARCHAR(40),
  ADD COLUMN IF NOT EXISTS jurusan VARCHAR(120),
  ADD COLUMN IF NOT EXISTS asal_kampus VARCHAR(160);
