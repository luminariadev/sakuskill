# Kontrak API: Lampiran Chat & Status Online

> Untuk: Anggota 5 (backend). Dari: Frontend (Anggota 3). Branch FE: `feat/fe-mvp`.
> FE sudah memakai kontrak ini. Sebelum backend siap, tombol lampiran menampilkan pesan
> "belum didukung server" dan status "Online" tidak tampil, jadi aplikasi tetap aman dipakai.

## 1. Status online

### Database (migrasi baru, mis. `009_presence_dan_lampiran_chat.sql`)

```sql
ALTER TABLE users ADD COLUMN IF NOT EXISTS terakhir_aktif TIMESTAMPTZ;
```

### Kapan diperbarui
Di middleware `authenticate`, setelah token valid:

```sql
UPDATE users SET terakhir_aktif = NOW()
WHERE user_id = $1
  AND (terakhir_aktif IS NULL OR terakhir_aktif < NOW() - INTERVAL '60 seconds');
```

Batas 60 detik supaya tidak menulis ke database di setiap request (chat memanggil server tiap 5 detik).

### Respons yang dibutuhkan FE
Tambahkan dua kolom ke **`GET /orders`** (daftar) dan **`GET /orders/:id`** (detail):

| Field | Tipe | Isi |
| :--- | :--- | :--- |
| `terakhir_aktif_pelanggan` | string ISO-8601 atau `null` | `users.terakhir_aktif` milik pelanggan |
| `terakhir_aktif_penyedia` | string ISO-8601 atau `null` | `users.terakhir_aktif` milik penyedia |

Contoh JOIN yang sudah ada (`up` = pelanggan, `uj` = penyedia):

```sql
up.terakhir_aktif AS terakhir_aktif_pelanggan,
uj.terakhir_aktif AS terakhir_aktif_penyedia
```

### Aturan di FE
- FE memilih kolom milik **lawan transaksi** (bukan dirinya sendiri).
- Tampil **"Online"** bila `terakhir_aktif` ≤ 2 menit dari waktu HP. Selain itu tidak menampilkan apa-apa.
- Bila kedua field tidak ada (backend lama), tidak ada status yang tampil.

## 2. Lampiran di chat pesanan

### Database

```sql
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_data   TEXT;          -- data URI base64
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_nama   VARCHAR(255);
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_tipe   VARCHAR(100); -- MIME, mis. image/jpeg
ALTER TABLE order_messages ADD COLUMN IF NOT EXISTS lampiran_ukuran INTEGER;      -- byte file asli

-- Pesan boleh hanya berisi lampiran tanpa teks.
ALTER TABLE order_messages DROP CONSTRAINT IF EXISTS order_messages_isi_pesan_check;
ALTER TABLE order_messages ALTER COLUMN isi_pesan DROP NOT NULL;
ALTER TABLE order_messages ADD CONSTRAINT order_messages_isi_atau_lampiran CHECK (
  (isi_pesan IS NOT NULL AND char_length(trim(isi_pesan)) > 0) OR lampiran_data IS NOT NULL
);
```

Penyimpanan base64 di database mengikuti pola `users.foto_profil` yang sudah ada (Vercel tidak punya disk permanen).

### `POST /orders/:id/messages`

```json
{
  "isi_pesan": "Ini contoh desainnya",
  "lampiran": {
    "nama": "referensi.jpg",
    "tipe": "image/jpeg",
    "ukuran": 245812,
    "data": "data:image/jpeg;base64,/9j/4AAQ..."
  }
}
```

Validasi (zod):
- `isi_pesan`: string opsional (maks 2000), **wajib bila `lampiran` kosong**.
- `lampiran`: objek opsional.
  - `nama`: wajib, maks 255.
  - `tipe`: wajib, salah satu dari:
    - gambar: `image/jpeg`, `image/png`, `image/webp`
    - dokumen: `application/pdf`, `application/msword`, `application/vnd.openxmlformats-officedocument.wordprocessingml.document`, `application/vnd.ms-excel`, `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `application/vnd.ms-powerpoint`, `application/vnd.openxmlformats-officedocument.presentationml.presentation`, `application/zip`, `text/plain`
  - `ukuran`: integer, maks **1.400.000** byte. Batas body JSON 2 MB, dan base64 membuat ukuran ±33% lebih besar.
  - `data`: string diawali `data:<tipe>;base64,`.
- Pelanggaran → **422 `VALIDATION_ERROR`** dengan `details[].field`, mis. `body.lampiran.ukuran`.

### Respons pesan (`GET` daftar dan hasil `POST`)
Kolom lama tetap, ditambah:

```json
{
  "message_id": "…",
  "sender_id": "…",
  "sender_nama": "Budi",
  "isi_pesan": "Ini contoh desainnya",
  "dibuat_pada": "2026-12-06T08:10:00.000Z",
  "lampiran": {
    "nama": "referensi.jpg",
    "tipe": "image/jpeg",
    "ukuran": 245812,
    "data": "data:image/jpeg;base64,/9j/4AAQ..."
  }
}
```

`lampiran` = `null` bila pesan tanpa lampiran.

Saran performa: kalau daftar pesan jadi berat, `GET /orders/:id/messages` boleh mengirim `lampiran.data = null` untuk file non-gambar, lalu sediakan `GET /orders/:id/messages/:messageId/lampiran`. Beri tahu FE bila memilih opsi ini.

### Keamanan
- Hanya pelanggan dan penyedia pada order itu yang boleh membaca atau mengirim pesan (aturan yang sudah ada).
- Tolak `tipe` di luar daftar.
- Cek `ukuran` terhadap panjang data yang sebenarnya setelah base64 di-decode, jangan percaya angka dari klien.

## 3. Checklist backend
- [ ] Migrasi 009 (presence + lampiran) di lokal dan Neon
- [ ] Middleware `authenticate` memperbarui `terakhir_aktif` (throttle 60 detik)
- [ ] `GET /orders` dan `GET /orders/:id` mengirim `terakhir_aktif_pelanggan` dan `terakhir_aktif_penyedia`
- [ ] Validasi dan penyimpanan `lampiran` di `POST /orders/:id/messages`
- [ ] `lampiran` ikut di respons `GET /orders/:id/messages`
- [ ] Opsional: hal yang sama untuk chat barter (`barter_messages`)
