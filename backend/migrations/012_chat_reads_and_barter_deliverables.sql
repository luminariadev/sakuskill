BEGIN;

CREATE TABLE IF NOT EXISTS chat_read_states (
    user_id UUID NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
    thread_type VARCHAR(16) NOT NULL CHECK (thread_type IN ('order', 'barter')),
    thread_id UUID NOT NULL,
    last_read_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, thread_type, thread_id)
);

ALTER TABLE barter_confirmations
    ADD COLUMN IF NOT EXISTS tautan_berkas TEXT;

CREATE INDEX IF NOT EXISTS idx_order_messages_order_time
    ON order_messages(order_id, dibuat_pada DESC);

CREATE INDEX IF NOT EXISTS idx_barter_messages_barter_time
    ON barter_messages(barter_id, dibuat_pada DESC);

CREATE INDEX IF NOT EXISTS idx_users_lower_email
    ON users((LOWER(email)));

COMMIT;
