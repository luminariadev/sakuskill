-- Migration 010: Tambah kolom tautan portofolio dan tag keahlian profil pengguna
BEGIN;

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS tautan_portofolio TEXT,
  ADD COLUMN IF NOT EXISTS keahlian_ditawarkan TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  ADD COLUMN IF NOT EXISTS keahlian_dicari TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[];

COMMIT;
