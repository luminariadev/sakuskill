const { z } = require('zod');

const registerSchema = z.object({
  body: z.object({
    nama: z
      .string({ required_error: 'Nama wajib diisi.' })
      .trim()
      .min(2, 'Nama minimal 2 karakter.')
      .max(150, 'Nama maksimal 150 karakter.'),
    email: z
      .string({ required_error: 'Email wajib diisi.' })
      .trim()
      .email('Format alamat email tidak valid.')
      .max(255, 'Email maksimal 255 karakter.')
      .transform((val) => val.toLowerCase()),
    kata_sandi: z
      .string({ required_error: 'Kata sandi wajib diisi.' })
      .min(8, 'Kata sandi minimal 8 karakter.')
      .max(100, 'Kata sandi maksimal 100 karakter.'),
    deskripsi_profil: z
      .string()
      .trim()
      .max(1000, 'Deskripsi profil maksimal 1000 karakter.')
      .optional()
      .nullable(),
    peran: z.enum(['Pelanggan', 'Penyedia Jasa']).optional(),
    kategori_pengguna: z.enum(['Mahasiswa', 'Umum']).optional().default('Mahasiswa'),
    nim: z.string().trim().max(40, 'NIM maksimal 40 karakter.').optional().nullable(),
    jurusan: z.string().trim().max(120, 'Jurusan maksimal 120 karakter.').optional().nullable(),
    asal_kampus: z.string().trim().max(160, 'Asal kampus maksimal 160 karakter.').optional().nullable(),
  }),
});

const loginSchema = z.object({
  body: z.object({
    email: z
      .string({ required_error: 'Email wajib diisi.' })
      .trim()
      .email('Format alamat email tidak valid.')
      .transform((val) => val.toLowerCase()),
    kata_sandi: z
      .string({ required_error: 'Kata sandi wajib diisi.' })
      .min(1, 'Kata sandi wajib diisi.'),
  }),
});

const emailField = z
  .string({ required_error: 'Email wajib diisi.' })
  .trim()
  .email('Format alamat email tidak valid.')
  .transform((val) => val.toLowerCase());

const verifyEmailSchema = z.object({
  body: z.object({
    email: emailField,
    kode: z
      .string({ required_error: 'Kode verifikasi wajib diisi.' })
      .trim()
      .regex(/^\d{6}$/, 'Kode verifikasi terdiri dari 6 digit angka.'),
  }),
});

const resendEmailSchema = z.object({
  body: z.object({ email: emailField }),
});

module.exports = {
  registerSchema,
  loginSchema,
  verifyEmailSchema,
  resendEmailSchema,
};
