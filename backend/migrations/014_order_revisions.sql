-- 014: Kuota & riwayat revisi hasil kerja pesanan (QA 2 #1).
-- Pelanggan boleh meminta revisi saat status 'completion_requested';
-- order kembali ke 'in_progress' dan kuota berkurang (batas default 2).
BEGIN;

ALTER TABLE orders ADD COLUMN IF NOT EXISTS revisi_terpakai INT NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS batas_revisi INT NOT NULL DEFAULT 2;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS catatan_revisi_terakhir TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS revisi_diminta_pada TIMESTAMPTZ;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'orders_revisi_terpakai_check'
    ) THEN
        ALTER TABLE orders
            ADD CONSTRAINT orders_revisi_terpakai_check
            CHECK (revisi_terpakai >= 0 AND revisi_terpakai <= batas_revisi);
    END IF;
END $$;

COMMIT;
