# Laporan Dokumentasi DevOps — SakuSkill

| Keterangan | Detail |
| :--- | :--- |
| **Proyek** | SakuSkill — Marketplace Jasa Mikro & Smart Barter Mahasiswa (UIN Sunan Gunung Djati Bandung, Kampus Cibiru) |
| **Role / Penanggung Jawab** | DevOps Engineer — Rizkia Nuari Fujiana (`luminariadev`) |
| **Tanggal Pembaruan** | 25 November 2026 |
| **Repositori & Branch Rilis** | `https://github.com/luminariadev/sakuskill` — Branch `release/v1.0.0-mvp` (Commit `529b30f`) |
| **Status Layanan** | **Live Production** (100% Cloud — tanpa backend lokal, tanpa kartu kredit) |

---

## 1. Ringkasan Eksekutif

Seluruh komponen platform **SakuSkill** (Backend REST API, Web Admin Portal, dan aplikasi mobile Android/Flutter) telah berhasil di-deploy ke infrastruktur cloud **Vercel + Neon PostgreSQL** dalam **satu project terpadu**. Aplikasi di HP kini dapat diakses melalui jaringan internet apa pun (Wi-Fi maupun kuota seluler) tanpa perlu menyalakan server atau database di laptop pengembang.

| Komponen Layanan | Lokasi / URL Produksi | Status |
| :--- | :--- | :--- |
| **Production Base URL** | `https://sakuskill.vercel.app` | Aktif (`200 OK`) |
| **Backend REST API** | `https://sakuskill.vercel.app/api/v1` | Aktif (`cle1` Serverless) |
| **API & DB Healthcheck** | `https://sakuskill.vercel.app/api/v1/health` | Aktif (`neondb` + PostGIS) |
| **Web Admin Portal** | `https://sakuskill.vercel.app/admin/` | Aktif (Edge CDN + Auto-Sync 15 dtk) |
| **Database Cloud** | Neon PostgreSQL 16 + PostGIS (`neondb`, AWS `us-east-2`) | Aktif (SSL + Pooler) |
| **Aplikasi Mobile (APK)** | `SakuSkill-release.apk` (`54.02 MB`, Flutter Release) | Siap Pasang Multi-Device |

---

## 2. Arsitektur Cloud Terpadu

Platform SakuSkill menggunakan pendekatan **1 Project / 1 Domain** agar operasional sederhana, hemat biaya (paket gratis), dan minim konfigurasi lintas domain:

```text
[ HP Android (SakuSkill-release.apk) ] ──HTTPS──┐
                                                ├──► [ Vercel Edge & Serverless (cle1 / us-east-2) ]
[ Browser Admin (/admin/) ]            ──HTTPS──┘       ├── /admin/*   ──► Aset Statis Web Admin (CDN)
                                                        └── /api/v1/*  ──► api/index.js (Express App)
                                                                                 │
                                                                           SSL + Pooler
                                                                                 ▼
                                                            [ Neon PostgreSQL 16 + PostGIS (us-east-2) ]
```

**Ringkasan Peran Tiap Lapisan:**
* **Frontend Mobile (`mobile/`):** 97 file Dart (Flutter). Terhubung permanen ke `https://sakuskill.vercel.app/api/v1` dengan batas timeout `30` detik di `app_config.dart`.
* **Web Admin Portal (`admin/`):** 26 file React 19 + Vite 8 + Tailwind CSS (tema Claymorphism & Glassmorphism). Disajikan melalui CDN Vercel di path `/admin/` dan melakukan *auto-sync polling* otomatis setiap **15 detik** ke database real (ditambah tombol **Segarkan** manual).
* **Backend API (`api/index.js` → `backend/src/app.js`):** 58 file JavaScript berbasis Node.js & Express. Ditempatkan di region **`cle1` (AWS `us-east-2`)** agar satu wilayah dengan database Neon sehingga latensi query tetap rendah.
* **Database Cloud (`Neon`):** PostgreSQL 16 + ekstensi `PostGIS` (untuk pencarian jasa radius sekitar kampus Cibiru `-6.9311, 107.7175`) dan `pgcrypto`. Pool koneksi di `database.js` disesuaikan khusus mode serverless (`max: 5`, `idleTimeoutMillis: 10000`, `allowExitOnIdle: true`).

---

## 3. Otomasi Build, Migrasi Database & Konfigurasi

Proses build dan deployment dirancang otomatis melalui 4 berkas utama:

1. **Konfigurasi Routing & Build (`vercel.json` & `package.json`):**
   * Menetapkan runtime Node `22.x`, region `cle1`, `installCommand` (`npm --prefix admin ci --include=dev && npm --prefix backend ci --omit=dev`), `buildCommand` (`node scripts/vercel-build.js`), dan `outputDirectory` (`vercel-public`).
   * Mengatur redirect `/admin` → `/admin/`, rewrite `/`, `/health`, `/api/(.*)` → `/api`, serta SPA fallback `/admin/(.*)` → `/admin/index.html`.
2. **Skrip Build & Migrasi Otomatis (`scripts/vercel-build.js`):**
   * Membangun aset produksi `admin/dist` lalu menyalinnya ke `vercel-public/admin`.
   * Menjalankan `backend/src/database/migrate.js` secara otomatis saat `DATABASE_URL` tersedia. Seluruh **7 skrip migrasi (`001`–`007`)** dicatat di tabel `schema_migrations` sehingga bersifat *idempoten* (tidak pernah menimpa atau menghapus data pengguna aktif saat redeploy) dan otomatis menyiapkan akun admin awal pada database baru.
3. **Optimasi Upload & Kebersihan Repositori (`.vercelignore` & `.gitignore`):**
   * `.vercelignore` mengecualikan `mobile/`, `*.apk`, `node_modules/`, `issue/`, `design/`, dan berkas lokal lain sehingga total unggahan ke Vercel hanya **`573.1 KB` (`131` file)** dan proses build selesai dalam ±12 detik.
   * `.gitignore` memastikan `.env*`, `.vercel/`, `vercel-public/`, `backend/logs/`, dan `*.apk` tidak pernah masuk ke repositori Git.
4. **Manajemen Environment Variables Produksi:**
   * Seluruh **8 variabel konfigurasi** disimpan terpusat dan terenkripsi di project Vercel `rizkia-nuari-fujianas-projects/sakuskill`: `DATABASE_URL` *(sensitive)*, `JWT_SECRET` *(sensitive)*, `NODE_ENV`, `API_PREFIX`, `JWT_EXPIRES_IN`, `DEFAULT_CAMPUS_LAT`, `DEFAULT_CAMPUS_LNG`, dan `DEFAULT_HYPERLOCAL_RADIUS_METERS`.

---

## 4. Rilis Mobile Flutter & Sinkronisasi Real-Time

* **Kualitas Kode & Pengujian:** Sebelum rilis, kode mobile diverifikasi melalui `flutter analyze` (**0 error**) serta `flutter test --no-pub --exclude-tags live` (**132 unit/widget test lulus**).
* **Artefak Rilis Siap Pasang:** File `SakuSkill-release.apk` (`54.02 MB`) dibangun dengan perintah release Flutter dan menyuntikkan `--dart-define=API_BASE_URL=https://sakuskill.vercel.app/api/v1`.
* **Alur Sinkronisasi:** Pendaftaran akun, unggah foto profil, penawaran jasa, pesanan escrow, barter, chat, dan laporan yang dilakukan pengguna di HP langsung tersimpan ke Neon PostgreSQL dan muncul otomatis pada Web Admin (`https://sakuskill.vercel.app/admin/`) dalam ≤15 detik.

---

## 5. Verifikasi Produksi & Operasional Harian

### Hasil Pengujian Live Pasca-Deploy (Tanpa Autentikasi Vercel)

| Endpoint / Pemeriksaan | Metode | Hasil Verifikasi |
| :--- | :--- | :--- |
| Root Service Info (`/`) | `GET` | `200 OK` — mengembalikan metadata layanan SakuSkill |
| Health Check Ringan (`/health`) | `GET` | `200 OK` — `status: "ok"` |
| Health Check API + DB (`/api/v1/health`) | `GET` | `200 OK` — `database.connected: true`, `postgis_enabled: true` |
| Web Admin Portal (`/admin` & `/admin/`) | `GET` | `307` → `/admin/`, `200 OK` HTML + JS bundle (`316.47 KB`) |
| Autentikasi & Dasbor Admin | `POST` / `GET` | `200 OK` — login `Administrator` & data dasbor Neon aktif |
| Katalog Layanan (`/api/v1/listings`) | `GET` | `200 OK` — respons JSON siap menerima data layanan baru |

### Panduan Operasional Singkat (Runbook)
* **Cek kesehatan sistem:** Buka `https://sakuskill.vercel.app/api/v1/health` di browser atau terminal.
* **Update & redeploy cloud:** Jalankan `vercel deploy --prod --yes --scope rizkia-nuari-fujianas-projects` dari folder root proyek.
* **Build ulang APK rilis:** Jalankan `flutter build apk --release --dart-define=API_BASE_URL=https://sakuskill.vercel.app/api/v1` di folder `mobile/`.
* **Rilis kode ke GitHub:** Commit perubahan terverifikasi lalu push ke branch `release/v1.0.0-mvp`.
