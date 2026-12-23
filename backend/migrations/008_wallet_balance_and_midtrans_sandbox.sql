BEGIN;

-- 1. Tambahkan kolom saldo_dompet pada tabel users dengan saldo awal uji coba Rp 100.000
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS saldo_dompet NUMERIC(12, 2) NOT NULL DEFAULT 100000.00;

-- Pastikan pengguna eksisting yang belum memiliki saldo ikut mendapat saldo uji coba 100k
UPDATE users
SET saldo_dompet = 100000.00
WHERE saldo_dompet IS NULL;

-- 2. Tabel riwayat mutasi dompet persisten (topup, bayar escrow, lepas dana, refund, penarikan)
CREATE TABLE IF NOT EXISTS wallet_mutations (
    mutation_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
    tipe VARCHAR(40) NOT NULL CHECK (
        tipe IN ('welcome_bonus', 'topup', 'escrow_debit', 'escrow_release', 'escrow_refund', 'withdraw')
    ),
    nominal NUMERIC(12, 2) NOT NULL,
    judul VARCHAR(150) NOT NULL,
    catatan TEXT,
    referensi VARCHAR(150) UNIQUE,
    dibuat_pada TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_wallet_mutations_user_id ON wallet_mutations(user_id, dibuat_pada DESC);

-- Catat mutasi saldo awal 100k untuk pengguna yang belum punya riwayat mutasi
INSERT INTO wallet_mutations (user_id, tipe, nominal, judul, catatan, referensi)
SELECT
    u.user_id,
    'welcome_bonus',
    u.saldo_dompet,
    'Saldo Awal Uji Coba SakuSkill',
    'Saldo simulasi Rp 100.000 otomatis untuk uji coba pemesanan & transaksi escrow.',
    'WELCOME-' || u.user_id::text
FROM users u
WHERE NOT EXISTS (
    SELECT 1 FROM wallet_mutations wm WHERE wm.user_id = u.user_id
)
ON CONFLICT (referensi) DO NOTHING;

-- 3. Kolom integrasi Midtrans Sandbox Snap pada tabel payments
ALTER TABLE payments ADD COLUMN IF NOT EXISTS midtrans_token TEXT;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS midtrans_redirect_url TEXT;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS midtrans_order_id VARCHAR(120);

COMMIT;
