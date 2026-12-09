-- Status online (terakhir aktif) dan lampiran pada chat pesanan.
-- Kontrak: docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md
BEGIN;

ALTER TABLE users ADD COLUMN IF NOT EXISTS terakhir_aktif TIMESTAMPTZ;

ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_data   TEXT;
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_nama   VARCHAR(255);
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_tipe   VARCHAR(100);
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_ukuran INTEGER;

-- Pesan boleh hanya berisi lampiran tanpa teks.
ALTER TABLE order_messages DROP CONSTRAINT IF EXISTS order_messages_isi_pesan_check;
ALTER TABLE order_messages ALTER COLUMN isi_pesan DROP NOT NULL;
ALTER TABLE order_messages DROP CONSTRAINT IF EXISTS order_messages_isi_atau_lampiran;
ALTER TABLE order_messages ADD CONSTRAINT order_messages_isi_atau_lampiran CHECK (
  (isi_pesan IS NOT NULL AND char_length(trim(isi_pesan)) > 0) OR lampiran_data IS NOT NULL
);

COMMIT;
