# SakuSkill

Platform **Marketplace Jasa Mikro Lokal & Smart Barter** berbasis keterampilan untuk mahasiswa dan masyarakat sekitar kampus.

---

## Tautan Deployment Produksi

- **Backend API:** `https://sakuskill-five.vercel.app/api/v1`
- **Health Check:** `https://sakuskill-five.vercel.app/api/v1/health`
- **Web Admin Portal:** `https://sakuskill-five.vercel.app/admin/`

---

## Fitur Utama

- **Autentikasi & Profil Pengguna:** Registrasi, login JWT, pengelolaan profil, foto profil ter-cache (`GET /api/v1/users/:id/avatar`), dan status mahasiswa.
- **Discovery & Peta Hiperlokal:** Pencarian jasa berbasis lokasi/radius (PostGIS), filter kategori/jenis layanan, dan peta interaktif dengan deck kartu layanan.
- **Smart Barter:** Pengajuan pertukaran keahlian tanpa uang, ruang diskusi barter, serta ruang kerja dan konfirmasi dua pihak.
- **Pesanan & Escrow (Simulasi / Midtrans Sandbox):**
  - Mode diskusi awal (`Chat Penyedia`) terpisah dari pengajuan pesanan resmi agar tidak membuat transaksi ganda.
  - Negosiasi harga/tenggat, persetujuan penyedia, batas waktu pembayaran **24 jam** dengan pembatalan otomatis bila kedaluwarsa, serta opsi pembatalan sebelum pembayaran lunas.
  - Pembayaran melalui Saldo Dompet SakuSkill atau Midtrans Sandbox, lengkap dengan proteksi pembayaran ganda atomik.
  - Pelacakan pengerjaan, permintaan revisi, perpanjangan waktu, penyelesaian pekerjaan, dan ulasan.
- **Chat & Lampiran:** Pengiriman pesan teks, foto, dan dokumen (PDF, Office, TXT, ZIP) dengan fitur unduh, buka eksternal, dan salin pesan/nama file.
- **Web Admin Portal:** Dashboard moderasi layanan, verifikasi akun, pemantauan escrow, dan penanganan laporan/sengketa.

---

## Arsitektur & Teknologi

| Komponen | Teknologi |
| --- | --- |
| **Mobile App (`mobile/`)** | Flutter & Dart (`flutter_map`, `http`, `flutter_secure_storage`, `image_picker`, `file_picker`, `crop_your_image`, `url_launcher`) |
| **Web Admin (`admin/`)** | React, Vite, Tailwind CSS |
| **Backend API (`backend/`)** | Node.js, Express, Zod, JWT, `pg`, Helmet, CORS |
| **Database** | PostgreSQL + PostGIS (Neon Serverless) |
| **Hosting** | Vercel (Serverless Functions region `sin1` + static Web Admin) |

---

## Struktur Direktori

```text
sakuskill/
├── admin/          # Web Admin Portal (React + Vite)
├── api/            # Entry point serverless Vercel
├── backend/        # REST API Express & migrasi database (001–017)
├── mobile/         # Aplikasi mobile Flutter (Android/iOS/Web/Desktop)
├── scripts/        # Skrip build Vercel & migrasi otomatis
├── package.json
├── vercel.json
├── LICENSE
└── README.md
```

---

## Cara Menjalankan di Lokal

### 1. Backend API (`backend/`)

```bash
cd backend
cp .env.example .env
# PowerShell: Copy-Item .env.example .env
```

Sesuaikan variabel koneksi database di `backend/.env` (atau jalankan PostgreSQL + PostGIS lewat `docker compose up -d` di folder `backend/`), lalu:

```bash
npm install
npm run db:migrate
npm run dev
```

Server berjalan di `http://localhost:3000/api/v1` (cek: `GET http://localhost:3000/api/v1/health`).

### 2. Web Admin (`admin/`)

```bash
cd admin
npm install
npm run dev
```

### 3. Aplikasi Mobile (`mobile/`)

```bash
cd mobile
flutter pub get
flutter run --dart-define=USE_MOCK_DATA=false --dart-define=API_BASE_URL=https://sakuskill-five.vercel.app/api/v1
```

Untuk build APK rilis Android:

```bash
flutter build apk --release --dart-define=USE_MOCK_DATA=false --dart-define=API_BASE_URL=https://sakuskill-five.vercel.app/api/v1
```

Untuk menjalankan pengujian otomatis lokal:

```bash
flutter analyze
flutter test --exclude-tags live
```

---

## Lisensi

Didistribusikan di bawah lisensi [MIT](LICENSE).
