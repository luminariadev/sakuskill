const { z } = require('zod');

const updateProfileSchema = z.object({
  body: z
    .object({
      nama: z
        .string()
        .trim()
        .min(2, 'Nama minimal 2 karakter.')
        .max(150, 'Nama maksimal 150 karakter.')
        .optional(),
      deskripsi_profil: z
        .string()
        .trim()
        .max(1000, 'Deskripsi profil maksimal 1000 karakter.')
        .nullable()
        .optional(),
      foto_profil: z
        .string()
        .trim()
        .max(500000, 'Ukuran foto profil terlalu besar (maks. ~350KB).')
        .refine(
          (v) => v === '' || v.startsWith('data:image/') || v.startsWith('https://'),
          { message: 'Format foto profil harus berupa gambar valid atau URL https.' }
        )
        .nullable()
        .optional(),
      skill_ids: z
        .array(z.coerce.number().int().positive())
        .max(20, 'Maksimal memilih 20 keterampilan.')
        .optional(),
      keahlian_ditawarkan: z
        .array(z.string().trim().min(1).max(60))
        .max(20, 'Maksimal 20 keahlian yang ditawarkan.')
        .optional(),
      keahlian_dicari: z
        .array(z.string().trim().min(1).max(60))
        .max(20, 'Maksimal 20 keahlian yang dicari.')
        .optional(),
      tautan_portofolio: z
        .string()
        .trim()
        .max(500, 'Tautan portofolio maksimal 500 karakter.')
        .refine(
          (v) => v === '' || v.startsWith('https://'),
          { message: 'Tautan portofolio harus diawali https://.' }
        )
        .nullable()
        .optional(),
    })
    .refine(
      (data) =>
        data.nama !== undefined ||
        data.deskripsi_profil !== undefined ||
        data.foto_profil !== undefined ||
        data.skill_ids !== undefined ||
        data.keahlian_ditawarkan !== undefined ||
        data.keahlian_dicari !== undefined ||
        data.tautan_portofolio !== undefined,
      {
        message: 'Minimal satu field profil harus dikirim untuk diperbarui.',
      }
    ),
});

const userIdParamSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID pengguna harus berupa UUID yang valid.'),
  }),
});

const verifyUserSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID pengguna harus berupa UUID yang valid.'),
  }),
  body: z.object({
    status_verifikasi: z.enum(['Belum Terverifikasi', 'Terverifikasi', 'Ditolak'], {
      required_error: 'status_verifikasi wajib diisi.',
    }),
  }),
});

module.exports = {
  updateProfileSchema,
  userIdParamSchema,
  verifyUserSchema,
};
