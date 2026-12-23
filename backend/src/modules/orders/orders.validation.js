const { z } = require('zod');

const createOrderSchema = z.object({
  body: z.object({
    listing_id: z.string({ required_error: 'listing_id wajib diisi.' }).uuid('Format listing_id harus berupa UUID.'),
    is_inquiry: z.boolean().optional().default(false),
    ruang_lingkup: z
      .string()
      .trim()
      .min(1, 'Kesepakatan ruang lingkup (scope) wajib diisi.')
      .max(3000, 'Ruang lingkup maksimal 3000 karakter.')
      .optional(),
    catatan_kebutuhan: z
      .string()
      .trim()
      .min(1, 'Catatan kebutuhan / scope wajib diisi.')
      .max(3000)
      .optional(),
    harga_kesepakatan: z.coerce
      .number()
      .min(0, 'Harga kesepakatan tidak boleh negatif.')
      .max(100000000)
      .optional(),
    tenggat_pekerjaan: z
      .string()
      .refine((val) => !Number.isNaN(Date.parse(val)), {
        message: 'Format tenggat_pekerjaan (deadline) tidak valid.',
      })
      .optional(),
  }).superRefine((data, ctx) => {
    const scope = (data.ruang_lingkup || data.catatan_kebutuhan || '').trim();
    if (!scope) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['ruang_lingkup'],
        message: 'Wajib mengisi ruang_lingkup (scope) atau catatan_kebutuhan pekerjaan.',
      });
    } else if (!data.is_inquiry && scope.length < 10) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['ruang_lingkup'],
        message: 'Kesepakatan ruang lingkup (scope) minimal 10 karakter.',
      });
    }
    if (!data.is_inquiry && !data.tenggat_pekerjaan) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['tenggat_pekerjaan'],
        message: 'tenggat_pekerjaan (deadline) wajib diisi (format ISO-8601 / YYYY-MM-DD).',
      });
    }
  }),
});

const submitInquirySchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    ruang_lingkup: z
      .string()
      .trim()
      .min(10, 'Kesepakatan ruang lingkup (scope) minimal 10 karakter.')
      .max(3000, 'Ruang lingkup maksimal 3000 karakter.')
      .optional(),
    catatan_kebutuhan: z
      .string()
      .trim()
      .min(10, 'Catatan kebutuhan / scope minimal 10 karakter.')
      .max(3000)
      .optional(),
    harga_kesepakatan: z.coerce
      .number()
      .min(0, 'Harga kesepakatan tidak boleh negatif.')
      .max(100000000)
      .optional(),
    tenggat_pekerjaan: z
      .string({ required_error: 'tenggat_pekerjaan (deadline) wajib diisi (format ISO-8601 / YYYY-MM-DD).' })
      .refine((val) => !Number.isNaN(Date.parse(val)), {
        message: 'Format tenggat_pekerjaan (deadline) tidak valid.',
      }),
  }).refine((data) => Boolean(data.ruang_lingkup || data.catatan_kebutuhan), {
    message: 'Wajib mengisi ruang_lingkup (scope) atau catatan_kebutuhan pekerjaan.',
    path: ['ruang_lingkup'],
  }),
});

const orderIdParamSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
});

const requestCompletionSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    tautan_berkas: z.string().trim().min(5, 'Tautan berkas hasil kerja minimal 5 karakter.').max(2000).optional(),
    catatan_penyedia: z.string().trim().max(2000).optional(),
    mockup_url: z.string().trim().max(2000).optional(),
  }).optional().default({}),
});

const createProposalSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    deskripsi_ruang_lingkup: z
      .string({ required_error: 'deskripsi_ruang_lingkup (scope) wajib diisi.' })
      .trim()
      .min(10, 'Deskripsi ruang lingkup minimal 10 karakter.')
      .max(3000),
    harga_tawaran: z.coerce
      .number({ required_error: 'harga_tawaran wajib diisi.' })
      .min(0, 'Harga tawaran tidak boleh negatif.'),
    tenggat_usulan: z
      .string()
      .refine((val) => !Number.isNaN(Date.parse(val)), {
        message: 'Format tenggat_usulan tidak valid.',
      })
      .optional(),
  }),
});

const acceptOrderSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    ruang_lingkup: z.string().trim().min(10).max(3000).optional(),
    harga_kesepakatan: z.coerce.number().min(0).optional(),
    tenggat_pekerjaan: z
      .string()
      .refine((val) => !Number.isNaN(Date.parse(val)), {
        message: 'Format tenggat_pekerjaan tidak valid.',
      })
      .optional(),
  }).optional().default({}),
});

const reasonBodySchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    alasan: z.string().trim().min(3).max(1000).optional(),
  }).optional().default({}),
});

const updateOrderStatusSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    status: z.string({ required_error: 'Target status wajib diisi.' }).trim(),
    alasan: z.string().trim().max(1000).optional(),
    ruang_lingkup: z.string().trim().min(10).max(3000).optional(),
    harga_kesepakatan: z.coerce.number().min(0).optional(),
    tenggat_pekerjaan: z.string().optional(),
  }),
});

const createOrderReviewSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    rating: z.coerce
      .number({ required_error: 'Rating wajib diisi.' })
      .int()
      .min(1, 'Rating minimal 1.')
      .max(5, 'Rating maksimal 5.'),
    rating_kualitas: z.coerce.number().int().min(1).max(5).optional(),
    rating_ketepatan_waktu: z.coerce.number().int().min(1).max(5).optional(),
    komentar: z.string().trim().min(3, 'Komentar ulasan minimal 3 karakter.').max(2000).optional(),
  }),
});

const LAMPIRAN_TIPE_DIIZINKAN = [
  'image/jpeg',
  'image/png',
  'image/webp',
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/zip',
  'text/plain',
];
// Batas ukuran file asli (byte); base64 membuatnya ±33% lebih besar dan body JSON dibatasi 2 MB.
const LAMPIRAN_MAKS_BYTE = 1400000;

const lampiranSchema = z
  .object({
    nama: z.string({ required_error: 'Nama lampiran wajib diisi.' }).trim().min(1).max(255),
    tipe: z.enum(LAMPIRAN_TIPE_DIIZINKAN, {
      errorMap: () => ({ message: 'Jenis file lampiran tidak didukung.' }),
    }),
    ukuran: z
      .number({ required_error: 'Ukuran lampiran wajib diisi.' })
      .int()
      .min(1)
      .max(LAMPIRAN_MAKS_BYTE, 'Ukuran lampiran maksimal 1,4 MB.'),
    data: z.string({ required_error: 'Data lampiran wajib diisi.' }),
  })
  .superRefine((lampiran, ctx) => {
    const prefix = `data:${lampiran.tipe};base64,`;
    if (!lampiran.data.startsWith(prefix)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['data'],
        message: `Data lampiran harus diawali ${prefix}`,
      });
      return;
    }
    // Jangan percaya angka dari klien: hitung byte asli dari base64.
    const base64 = lampiran.data.slice(prefix.length);
    if (!/^[A-Za-z0-9+/]*={0,2}$/.test(base64)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['data'], message: 'Data lampiran bukan base64 yang valid.' });
      return;
    }
    const padding = base64.endsWith('==') ? 2 : base64.endsWith('=') ? 1 : 0;
    const byteAsli = Math.floor((base64.length * 3) / 4) - padding;
    if (byteAsli > LAMPIRAN_MAKS_BYTE) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['ukuran'], message: 'Ukuran lampiran maksimal 1,4 MB.' });
    }
  });

const createOrderMessageSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z
    .object({
      isi_pesan: z.string().trim().max(2000, 'Pesan maksimal 2000 karakter.').optional(),
      lampiran: lampiranSchema.optional(),
    })
    .superRefine((body, ctx) => {
      if (!body.lampiran && !(body.isi_pesan && body.isi_pesan.length > 0)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['isi_pesan'],
          message: 'Pesan tidak boleh kosong.',
        });
      }
    }),
});

const requestRevisionSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    catatan_revisi: z
      .string({ required_error: 'Catatan revisi wajib diisi.' })
      .trim()
      .min(10, 'Jelaskan bagian yang perlu direvisi (minimal 10 karakter).')
      .max(2000, 'Catatan revisi maksimal 2000 karakter.'),
  }),
});

const requestTimeExtensionSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    tambahan_jam: z.coerce
      .number({ required_error: 'tambahan_jam wajib diisi.' })
      .int()
      .min(1, 'Tambahan waktu minimal 1 jam.')
      .max(168, 'Tambahan waktu maksimal 168 jam (7 hari).'),
    alasan: z
      .string({ required_error: 'Alasan permintaan tambahan waktu wajib diisi.' })
      .trim()
      .min(5, 'Alasan minimal 5 karakter.')
      .max(1000, 'Alasan maksimal 1000 karakter.'),
  }),
});

const decideTimeExtensionSchema = z.object({
  params: z.object({
    id: z.string().uuid('Format ID order harus berupa UUID yang valid.'),
  }),
  body: z.object({
    disetujui: z.boolean({ required_error: 'Field disetujui (true/false) wajib diisi.' }),
  }),
});

module.exports = {
  createOrderSchema,
  submitInquirySchema,
  orderIdParamSchema,
  requestCompletionSchema,
  createProposalSchema,
  acceptOrderSchema,
  reasonBodySchema,
  updateOrderStatusSchema,
  createOrderReviewSchema,
  createOrderMessageSchema,
  requestTimeExtensionSchema,
  decideTimeExtensionSchema,
  requestRevisionSchema,
};