# Laporan Audit & Implementasi Security — SakuSkill

| Keterangan | Detail |
| :--- | :--- |
| **Proyek** | SakuSkill — Marketplace Jasa Mikro & Smart Barter Mahasiswa (UIN Sunan Gunung Djati Bandung, Kampus Cibiru) |
| **Role / Penanggung Jawab** | Security Engineer — Rizkia Nuari Fujiana (`luminariadev`) |
| **Tanggal Pembaruan** | 25 November 2026 |
| **Lingkup Evaluasi** | Backend Express (`api/` & `backend/`), Web Admin React/Vite (`admin/`), Mobile Flutter (`mobile/`), Infrastruktur Vercel + Neon |
| **Target Produksi** | `https://sakuskill.vercel.app` & `https://sakuskill.vercel.app/admin/` |

---

## 1. Ringkasan Eksekutif & Status Keamanan

Evaluasi keamanan dilakukan menyeluruh pada lapisan backend, Web Admin, aplikasi mobile, dan infrastruktur cloud **Vercel + Neon** sebelum dan sesudah deployment produksi. Seluruh kontrol inti keamanan — mulai dari proteksi injeksi SQL, hashing kata sandi, pencabutan sesi JWT, pembatasan hak akses admin, validasi input, hingga enkripsi transport dan penyimpanan rahasia — telah aktif dan terverifikasi.

| Aspek Keamanan | Cakupan / Implementasi Terverifikasi | Status |
| :--- | :--- | :--- |
| **Proteksi SQL Injection** | `58` file JS backend, `145` pemanggilan query `pg` seluruhnya memakai *parameterized query* (`$1, $2`) | **Aman (0 temuan)** |
| **Proteksi XSS (Web Admin & Mobile)** | `26` file `admin/src` menggunakan JSX auto-escaping (**0** `dangerouslySetInnerHTML`); mobile render native Flutter | **Aman (0 temuan)** |
| **Keamanan Kata Sandi** | Hashing `bcryptjs` (10 *salt rounds*), tanpa penyimpanan plaintext | **Aktif** |
| **Autentikasi & Pencabutan Sesi** | JWT `HS256` (masa berlaku `7d`) + `jti` unik + tabel `revoked_tokens` saat logout | **Aktif** |
| **Kontrol Akses (RBAC & Anti-IDOR)** | Middleware `authenticate` & `requireAdmin` pada seluruh `/api/v1/admin/*`; validasi kepemilikan pada order & barter | **Aktif** |
| **Proteksi Brute Force & Flood** | `express-rate-limit` (Auth: `12` req/menit, Global: `150` req/menit) + batas body JSON `2 MB` | **Aktif** |
| **Enkripsi Transport & Secrets** | HTTPS TLS via Vercel Edge, koneksi Neon `sslmode=require&channel_binding=require`, secret terenkripsi di Vercel | **Aktif** |

---

## 2. Kontrol Keamanan Per Lapisan

### A. Autentikasi, Manajemen Sesi & Penyimpanan Kredensial
* **Password Hashing:** Kata sandi pengguna di-hash menggunakan `bcryptjs` dengan *work factor* `10` (`auth.service.js`), sehingga kredensial asli tidak pernah tersimpan di database.
* **JWT Stateful Revocation:** Setiap token memiliki pengenal unik (`jti` berbasis `crypto.randomUUID()`). Saat pengguna logout, `jti` dicatat ke tabel `revoked_tokens` dan diperiksa di `auth.middleware.js` pada setiap permintaan terproteksi.
* **Keamanan Sesi Mobile & Admin:** Di Flutter (`session_store.dart`), token disimpan menggunakan `flutter_secure_storage` dan aplikasi otomatis mengeluarkan pengguna (*auto-logout*) bila menerima HTTP `401`. Di Web Admin (`adminApi.js`), login memvalidasi peran `Administrator` dan otomatis membersihkan sesi saat token tidak valid.

### B. Otorisasi, Anti-IDOR & Integritas Transaksi
* **Isolasi Endpoint Admin:** Seluruh rute di `admin.routes.js` dilindungi kombinasi `authenticate` + `requireAdmin`, sehingga akun non-admin otomatis ditolak dengan HTTP `403 ADMIN_PERMISSION_REQUIRED`.
* **Proteksi Kepemilikan Transaksi & Pembayaran:** Akses detail, chat, pembatalan, dan penyelesaian order maupun barter hanya diizinkan bagi pihak yang terlibat. Pada modul pembayaran (`payments.validation.js`), middleware `rejectClientStatusOverride` menolak permintaan bila client mencoba memanipulasi status pembayaran secara sepihak.
* **Integritas Akademik & Jejak Audit:** Moderasi Web Admin menyaring indikasi pelanggaran *Anti-Joki* (sudah disempurnakan agar istilah etika seperti *"anti-joki"* tidak memicu *false positive*), dan aksi moderasi/transaksi penting direkam pada tabel `audit_logs`.

### C. Validasi Input & Proteksi API
* **Validasi Skema `zod`:** Seluruh input registrasi, profil, layanan, order, barter, dan laporan divalidasi ketat. Khusus `foto_profil` (`users.validation.js`), ukuran dibatasi maksimal `500.000` karakter (~350 KB) dan hanya menerima format `data:image/` atau URL `https://` guna mencegah payload berbahaya atau membebani server.
* **Hardening Header & Anti-Flood:** Express menerapkan `helmet()` (menghapus header `X-Powered-By`, menyuntikkan header proteksi MIME & framing), membatasi payload JSON `2 MB`, serta mengaktifkan `authRateLimiter` (`12` req/menit) dan `globalRateLimiter` (`150` req/menit, mengecualikan `/health` & aset statis `/admin/assets`).

### D. Keamanan Cloud, Database & Rahasia (*Secrets*)
* **Isolasi Rahasia:** `DATABASE_URL` dan `JWT_SECRET` (64 karakter hex acak) disimpan sebagai variabel terenkripsi (`--sensitive`) di Vercel, tidak pernah ditulis ke kode sumber atau repositori Git.
* **Perlindungan Berkas Lokal & Serverless:** `.gitignore` dan `.vercelignore` mencegah berkas sensitif (`.env*`, `.vercel/`, `backend/logs/`, serta folder `issue/` berisi laporan & tangkapan layar QA) ikut ter-commit atau terunggah saat deploy. Pada runtime serverless Vercel, `logger.middleware.js` menulis log ke stdout Vercel tanpa menyentuh filesystem *read-only*, dan error handler menyembunyikan *stack trace* internal dari respons client.

---

## 3. Ringkasan Temuan Audit & Perbaikan (Remediasi)

| No | Area / Risiko | Perbaikan yang Diterapkan | Status |
| :--- | :--- | :--- | :--- |
| 1 | Risiko *brute force* login & HTTP flood | Pemasangan `authRateLimiter` (12/mnt), `globalRateLimiter` (150/mnt), dan batas JSON `2 MB` | **Selesai** |
| 2 | Manipulasi status pembayaran / akses IDOR | Penegakan `rejectClientStatusOverride`, validasi aktor transaksi, serta pemisahan `requireAdmin` | **Selesai** |
| 3 | Risiko payload `foto_profil` & *false positive* moderasi | Validasi `zod` khusus `data:image/` / `https://` maks ~350 KB dan perbaikan pola deteksi Anti-Joki | **Selesai** |
| 4 | Risiko migrasi ulang menghapus tabel produksi | Penambahan tabel pelacak `schema_migrations` agar skrip migrasi `001`–`007` bersifat idempoten | **Selesai** |
| 5 | Crash filesystem *read-only* di cloud serverless | Pengamanan `logger.middleware.js` dan optimasi SSL/pool `database.js` untuk Vercel + Neon | **Selesai** |
| 6 | Potensi kebocoran berkas QA & rahasia lokal | Penyaringan ketat melalui `.gitignore`, `.vercelignore`, serta penyimpanan secret `--sensitive` di Vercel | **Selesai** |

---

## 4. Rekomendasi Penguatan Pasca-Deploy

Untuk meningkatkan ketahanan keamanan menuju skala produksi yang lebih luas, disarankan 4 langkah lanjutan berikut:

1. **Ubah Kata Sandi Admin Bawaan:** Segera ganti kata sandi akun `admin@sakuskill.ac.id` setelah login pertama di `https://sakuskill.vercel.app/admin/`.
2. **Nonaktifkan Cleartext Traffic di Release Android:** Pindahkan atribut `android:usesCleartextTraffic="true"` pada `mobile/android/app/src/main/AndroidManifest.xml` agar hanya aktif di varian `debug`, karena aplikasi produksi kini 100% berkomunikasi melalui HTTPS.
3. **Perketat CORS & Cek Status Akun Terblokir:** Batasi konfigurasi `cors()` produksi khusus ke origin resmi (`https://sakuskill.vercel.app`) dan tambahkan pengecekan kolom `status_akun` pada `auth.middleware.js` agar akun yang diberi sanksi pembekuan oleh admin langsung tertolak saat memanggil API.
4. **Proteksi Branch & Rate Limiter Terdistribusi:** Aktifkan *branch protection* pada `main` dan `release/v1.0.0-mvp` di GitHub, serta pertimbangkan backend rate-limiter terdistribusi (mis. Upstash Redis) jika jumlah pengguna aktif melampaui skala MVP kampus.
