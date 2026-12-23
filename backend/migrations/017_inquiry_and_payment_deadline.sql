BEGIN;

ALTER TABLE orders
  ADD COLUMN IF NOT EXISTS is_inquiry BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS batas_pembayaran TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_orders_unpaid_deadline
  ON orders (batas_pembayaran)
  WHERE status_kode = 'accepted' AND batas_pembayaran IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_orders_active_listing_customer
  ON orders (listing_id, pelanggan_id)
  WHERE status_kode NOT IN ('completed', 'rejected', 'cancelled');

COMMIT;
