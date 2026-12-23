const ordersRepository = require('./orders.repository');
const paymentsRepository = require('../payments/payments.repository');
const AppError = require('../../utils/AppError');
const { markThreadRead } = require('../../utils/chatReads');

const ORDER_STATUS_MAP = {
  requested: 'Diajukan',
  negotiating: 'Dalam Negosiasi',
  accepted: 'Disepakati',
  in_progress: 'Dikerjakan',
  completion_requested: 'Menunggu Konfirmasi',
  completed: 'Selesai',
  rejected: 'Ditolak',
  cancelled: 'Dibatalkan',
};

const NORMALIZE_STATUS_INPUT = {
  requested: 'requested',
  diajukan: 'requested',
  negotiating: 'negotiating',
  'dalam negosiasi': 'negotiating',
  accepted: 'accepted',
  disepakati: 'accepted',
  in_progress: 'in_progress',
  dikerjakan: 'in_progress',
  completion_requested: 'completion_requested',
  'menunggu konfirmasi': 'completion_requested',
  completed: 'completed',
  selesai: 'completed',
  rejected: 'rejected',
  ditolak: 'rejected',
  cancelled: 'cancelled',
  canceled: 'cancelled',
  dibatalkan: 'cancelled',
};

class OrdersService {
  assertParticipant(order, user) {
    const isAdmin = user.peran === 'Administrator';
    const isCustomer = order.pelanggan_id === user.user_id;
    const isProvider = order.penyedia_id === user.user_id;
    if (!isCustomer && !isProvider && !isAdmin) {
      throw new AppError(
        'Akses ditolak. Pengguna di luar transaksi tidak diizinkan mengakses atau mengubah status order ini.',
        403,
        'FORBIDDEN_NOT_PARTICIPANT'
      );
    }
    return { isCustomer, isProvider, isAdmin };
  }

  buildOpponent(order, viewerUserId) {
    if (!order || !viewerUserId) return null;
    if (order.penyedia_id === viewerUserId) {
      return {
        user_id: order.pelanggan_id,
        nama: order.nama_pelanggan,
        peran: 'Pelanggan',
        foto_profil: order.foto_profil_pelanggan || null,
      };
    }
    if (order.pelanggan_id === viewerUserId) {
      return {
        user_id: order.penyedia_id,
        nama: order.nama_penyedia,
        peran: 'Penyedia Jasa',
        foto_profil: order.foto_profil_penyedia || null,
      };
    }
    return null;
  }

  async withOrderContext(order, viewerUserId, paymentOverride) {
    if (!order) return order;
    const lawan_transaksi = this.buildOpponent(order, viewerUserId);
    const payment =
      paymentOverride !== undefined
        ? paymentOverride
        : await paymentsRepository.findByOrderId(order.order_id);
    return {
      ...order,
      ...(lawan_transaksi ? { lawan_transaksi } : {}),
      payment,
    };
  }

  async createOrder(userId, payload) {
    const gig = await ordersRepository.findGigForOrder(payload.listing_id);
    if (!gig || gig.status !== 'Aktif') {
      throw new AppError(
        'Gig / layanan tidak ditemukan atau sedang tidak aktif.',
        404,
        'GIG_NOT_FOUND'
      );
    }

    if (gig.penyedia_id === userId) {
      throw new AppError(
        'Anda tidak dapat membuat pesanan (order) pada gig milik Anda sendiri.',
        400,
        'CANNOT_ORDER_OWN_GIG'
      );
    }

    if (gig.tipe_penawaran === 'Barter') {
      throw new AppError(
        'Gig ini hanya menerima penawaran Barter. Gunakan endpoint /api/v1/barter.',
        400,
        'GIG_BARTER_ONLY'
      );
    }

    const isInquiry = Boolean(payload.is_inquiry);

    if (isInquiry) {
      const existing = await ordersRepository.findActiveOrderForListing(userId, gig.listing_id);
      if (existing) {
        return this.withOrderContext(existing, userId);
      }
    } else {
      const existingInquiry = await ordersRepository.findActiveOrderForListing(
        userId,
        gig.listing_id,
        { onlyInquiry: true }
      );
      if (existingInquiry) {
        const scopeText = (payload.ruang_lingkup || payload.catatan_kebutuhan).trim();
        const finalPrice =
          payload.harga_kesepakatan !== undefined
            ? Number(payload.harga_kesepakatan)
            : Number(gig.harga);
        const deadlineDate = new Date(payload.tenggat_pekerjaan);
        const upgraded = await ordersRepository.upgradeInquiryToOrder(existingInquiry.order_id, {
          ruangLingkup: scopeText,
          hargaKesepakatan: finalPrice,
          tenggatPekerjaan: deadlineDate.toISOString(),
        });
        await ordersRepository.writeAuditLog({
          aktorId: userId,
          aksi: 'SUBMIT_INQUIRY_TO_ORDER',
          objekId: upgraded.order_id,
          statusSebelum: existingInquiry.status_kode,
          statusSesudah: 'requested',
        });
        const withCtx = await this.withOrderContext(upgraded, userId, null);
        return { ...withCtx, upgraded_from_inquiry: true };
      }
    }

    const scopeText = (payload.ruang_lingkup || payload.catatan_kebutuhan).trim();
    const finalPrice =
      payload.harga_kesepakatan !== undefined ? Number(payload.harga_kesepakatan) : Number(gig.harga);
    const deadlineDate = payload.tenggat_pekerjaan
      ? new Date(payload.tenggat_pekerjaan)
      : new Date(Date.now() + 3 * 24 * 60 * 60 * 1000);

    const created = await ordersRepository.createOrder({
      listingId: gig.listing_id,
      pelangganId: userId,
      penyediaId: gig.penyedia_id,
      snapshotJudul: gig.judul,
      snapshotHarga: gig.harga,
      snapshotKetentuan: gig.deskripsi,
      ruangLingkup: scopeText,
      hargaKesepakatan: finalPrice,
      tenggatPekerjaan: deadlineDate.toISOString(),
      isInquiry,
    });

    await ordersRepository.writeAuditLog({
      aktorId: userId,
      aksi: isInquiry ? 'CREATE_ORDER_INQUIRY' : 'CREATE_ORDER',
      objekId: created.order_id,
      statusSebelum: null,
      statusSesudah: isInquiry ? 'negotiating' : 'requested',
    });

    return this.withOrderContext(created, userId, null);
  }

  async submitInquiryOrder(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    const { isCustomer } = this.assertParticipant(order, user);
    if (!isCustomer) {
      throw new AppError(
        'Hanya Pelanggan yang dapat mengajukan draf diskusi menjadi pesanan resmi.',
        403,
        'FORBIDDEN_ROLE_ACTION'
      );
    }
    if (!['negotiating', 'requested'].includes(order.status_kode)) {
      throw new AppError(
        `Pesanan berstatus '${order.status_kode}' dan tidak dapat diajukan ulang.`,
        400,
        'INVALID_STATE_TRANSITION'
      );
    }
    const scopeText = (payload.ruang_lingkup || payload.catatan_kebutuhan).trim();
    const finalPrice =
      payload.harga_kesepakatan !== undefined
        ? Number(payload.harga_kesepakatan)
        : Number(order.harga_kesepakatan);
    const deadlineDate = new Date(payload.tenggat_pekerjaan);

    const updated = await ordersRepository.upgradeInquiryToOrder(orderId, {
      ruangLingkup: scopeText,
      hargaKesepakatan: finalPrice,
      tenggatPekerjaan: deadlineDate.toISOString(),
    });

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'SUBMIT_INQUIRY_TO_ORDER',
      objekId: orderId,
      statusSebelum: order.status_kode,
      statusSesudah: 'requested',
    });

    return this.withOrderContext(updated, user.user_id);
  }

  async listMyOrders(userId, query = {}) {
    await ordersRepository.expireOverdueUnpaidOrders({ userId });
    return ordersRepository.findByUser(userId, query);
  }

  async getOrderDetail(orderId, user) {
    await ordersRepository.expireOverdueUnpaidOrders({ orderId });
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertParticipant(order, user);
    return this.withOrderContext(order, user.user_id);
  }

  async submitProposal(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertParticipant(order, user);

    const isAppealProposal = String(payload.deskripsi_ruang_lingkup || '')
      .trim()
      .startsWith('Banding (');

    const allowedStatuses = isAppealProposal
      ? ['requested', 'negotiating', 'in_progress', 'cancelled']
      : ['requested', 'negotiating'];

    if (!allowedStatuses.includes(order.status_kode)) {
      throw new AppError(
        `Proposal tidak dapat diajukan karena status order saat ini adalah '${order.status_kode}'.`,
        400,
        'INVALID_STATE_TRANSITION'
      );
    }

    const updated = await ordersRepository.addProposal({
      orderId,
      pengajuId: user.user_id,
      hargaTawaran: payload.harga_tawaran,
      deskripsiRuangLingkup: payload.deskripsi_ruang_lingkup,
      tenggatUsulan: payload.tenggat_usulan ? new Date(payload.tenggat_usulan).toISOString() : null,
    });

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: isAppealProposal ? 'SUBMIT_APPEAL_50_50' : 'PROPOSE_ORDER_TERMS',
      objekId: orderId,
      statusSebelum: order.status_kode,
      statusSesudah: isAppealProposal ? order.status_kode : 'negotiating',
    });

    return this.withOrderContext(updated, user.user_id);
  }

  async transitionStatus(orderId, user, targetStatusInput, extraPayload = {}) {
    await ordersRepository.expireOverdueUnpaidOrders({ orderId });
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }

    const { isCustomer, isProvider } = this.assertParticipant(order, user);

    const normalizedTarget = NORMALIZE_STATUS_INPUT[String(targetStatusInput).toLowerCase().trim()];
    if (!normalizedTarget) {
      throw new AppError(
        `Target status '${targetStatusInput}' tidak dikenali dalam siklus hidup order.`,
        400,
        'INVALID_STATUS_VALUE'
      );
    }

    const currentStatus = order.status_kode;

    const transitionRules = {
      accepted: {
        allowedFrom: ['requested', 'negotiating'],
        actorCheck: () => isProvider,
        actorError: 'Hanya Penyedia Jasa yang dapat menyetujui (accept) order.',
      },
      rejected: {
        allowedFrom: ['requested', 'negotiating'],
        actorCheck: () => isProvider,
        actorError: 'Hanya Penyedia Jasa yang dapat menolak (reject) order.',
      },
      in_progress: {
        allowedFrom: ['accepted'],
        actorCheck: () => isProvider,
        actorError: 'Hanya Penyedia Jasa yang dapat memulai pengerjaan (in_progress).',
      },
      completion_requested: {
        allowedFrom: ['in_progress'],
        actorCheck: () => isProvider,
        actorError: 'Hanya Penyedia Jasa yang dapat mengajukan klaim selesai (completion_requested).',
      },
      completed: {
        allowedFrom: ['completion_requested'],
        actorCheck: () => isCustomer,
        actorError: 'Hanya Pelanggan yang dapat mengonfirmasi penyelesaian akhir (completed).',
      },
      cancelled: {
        allowedFrom: ['requested', 'negotiating', 'accepted', 'in_progress'],
        actorCheck: () => isCustomer || isProvider,
        actorError: 'Hanya Pelanggan atau Penyedia pada pesanan ini yang dapat membatalkan order.',
      },
    };

    const rule = transitionRules[normalizedTarget];
    if (!rule || !rule.allowedFrom.includes(currentStatus)) {
      throw new AppError(
        `Transisi status ilegal: tidak dapat mengubah status order dari '${currentStatus}' menjadi '${normalizedTarget}'.`,
        400,
        'INVALID_STATE_TRANSITION'
      );
    }

    if (!rule.actorCheck()) {
      throw new AppError(rule.actorError, 403, 'FORBIDDEN_ROLE_ACTION');
    }

    if (normalizedTarget === 'accepted' && order.is_inquiry) {
      throw new AppError(
        'Pelanggan belum mengajukan pesanan resmi. Minta pelanggan menekan tombol Ajukan Pesanan terlebih dahulu.',
        400,
        'INQUIRY_NOT_SUBMITTED'
      );
    }

    const paymentRecord = await paymentsRepository.findByOrderId(orderId);
    const isPaymentSuccess = paymentRecord?.status_kode === 'success';

    if (normalizedTarget === 'cancelled') {
      if (currentStatus === 'accepted' && isPaymentSuccess) {
        throw new AppError(
          'Pesanan sudah dibayar dan dana telah masuk ke Escrow. Pembatalan langsung tidak diperbolehkan sebelum melewati tenggat pengerjaan.',
          400,
          'ORDER_ALREADY_PAID'
        );
      }
      if (!isCustomer) {
        const payDue = order.batas_pembayaran ? new Date(order.batas_pembayaran) : null;
        const canProviderCancel =
          isProvider &&
          currentStatus === 'accepted' &&
          !isPaymentSuccess &&
          payDue &&
          payDue <= new Date();
        if (!canProviderCancel) {
          throw new AppError(
            'Hanya Pelanggan yang dapat membatalkan pesanan sebelum batas waktu pembayaran 24 jam berakhir.',
            403,
            'FORBIDDEN_ROLE_ACTION'
          );
        }
      }
    }

    // Jika membatalkan order yang sedang in_progress, wajib sudah melewati tenggat pengerjaan
    if (normalizedTarget === 'cancelled' && currentStatus === 'in_progress') {
      const deadline = order.tenggat_pekerjaan ? new Date(order.tenggat_pekerjaan) : null;
      if (!deadline || deadline > new Date()) {
        throw new AppError(
          'Order yang sedang dikerjakan hanya dapat dibatalkan pelanggan apabila sudah melewati tenggat pengerjaan.',
          400,
          'ORDER_NOT_OVERDUE'
        );
      }
    }

    // Order HANYA boleh lanjut ke in_progress setelah payment berstatus "success"!
    if (normalizedTarget === 'in_progress') {
      if (!paymentRecord) {
        throw new AppError(
          'Order belum dapat dimulai (in_progress) karena pelanggan belum melakukan simulasi pembayaran (record payment belum ada).',
          400,
          'PAYMENT_REQUIRED_BEFORE_START'
        );
      }
      if (paymentRecord.status_kode !== 'success') {
        throw new AppError(
          `Order tidak dapat dilanjutkan ke 'in_progress' karena status pembayaran saat ini adalah '${paymentRecord.status_kode}' (${paymentRecord.status_pembayaran}). Order hanya boleh lanjut setelah payment 'success'.`,
          400,
          'PAYMENT_REQUIRED_BEFORE_START'
        );
      }
    }

    const updated = await ordersRepository.updateOrderState(orderId, {
      statusPesanan: ORDER_STATUS_MAP[normalizedTarget],
      statusKode: normalizedTarget,
      ruangLingkup: extraPayload.ruang_lingkup,
      hargaKesepakatan: extraPayload.harga_kesepakatan,
      tenggatPekerjaan: extraPayload.tenggat_pekerjaan
        ? new Date(extraPayload.tenggat_pekerjaan).toISOString()
        : undefined,
      alasanPembatalan: extraPayload.alasan,
      markCompletedNow: normalizedTarget === 'completed',
      tautanBerkas: extraPayload.tautan_berkas,
      catatanPenyedia: extraPayload.catatan_penyedia,
      mockupUrl: extraPayload.mockup_url,
      markDeliverableNow: normalizedTarget === 'completion_requested',
    });

    if (normalizedTarget === 'completed') {
      await paymentsRepository.releaseEscrowToProviderWallet(order);
    } else if (normalizedTarget === 'cancelled' || normalizedTarget === 'rejected') {
      await paymentsRepository.refundEscrowToCustomerWallet(order);
    }

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'ORDER_STATUS_' + normalizedTarget.toUpperCase(),
      objekId: orderId,
      statusSebelum: currentStatus,
      statusSesudah: normalizedTarget,
    });

    return this.withOrderContext(updated, user.user_id);
  }

  async createReview(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }

    const { isCustomer } = this.assertParticipant(order, user);
    if (!isCustomer) {
      throw new AppError(
        'Hanya Pelanggan pada order ini yang dapat memberikan ulasan layanan.',
        403,
        'FORBIDDEN_ROLE_ACTION'
      );
    }

    if (order.status_kode !== 'completed') {
      throw new AppError(
        `Ulasan (review) hanya dapat diberikan setelah order berstatus 'completed' (status saat ini: '${order.status_kode}').`,
        400,
        'ORDER_NOT_COMPLETED'
      );
    }

    const existingReview = await ordersRepository.findReviewByOrderAndAuthor(orderId, user.user_id);
    if (existingReview) {
      throw new AppError(
        'Anda sudah memberikan ulasan untuk order ini.',
        409,
        'REVIEW_ALREADY_EXISTS'
      );
    }

    const review = await ordersRepository.createReview({
      orderId,
      pemberiId: user.user_id,
      penerimaId: order.penyedia_id,
      rating: payload.rating,
      ratingKualitas: payload.rating_kualitas,
      ratingKetepatanWaktu: payload.rating_ketepatan_waktu,
      komentar: payload.komentar,
    });

    return review;
  }

  async listOrderMessages(orderId, user) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertParticipant(order, user);
    const [messages] = await Promise.all([
      ordersRepository.findMessagesByOrderId(orderId),
      markThreadRead(user.user_id, 'order', orderId).catch(() => {}),
    ]);
    return messages;
  }

  async sendOrderMessage(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertParticipant(order, user);

    const created = await ordersRepository.createMessage({
      orderId,
      senderId: user.user_id,
      isiPesan: (payload.isi_pesan || '').trim(),
      lampiran: payload.lampiran || null,
    });
    await markThreadRead(user.user_id, 'order', orderId).catch(() => {});
    return created;
  }

  async markOrderRead(orderId, user) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertParticipant(order, user);
    await markThreadRead(user.user_id, 'order', orderId);
    return { read: true };
  }

  /**
   * Pelanggan meminta revisi hasil kerja (QA 2 #1). Hanya saat status
   * 'completion_requested' dan kuota revisi belum habis; order kembali ke
   * 'in_progress' dan catatan revisi dikirim sebagai pesan chat ke penyedia.
   */
  async requestRevision(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    if (order.pelanggan_id !== user.user_id) {
      throw new AppError(
        'Hanya pelanggan pada order ini yang dapat meminta revisi.',
        403,
        'FORBIDDEN_ROLE'
      );
    }
    if (order.status_kode !== 'completion_requested') {
      throw new AppError(
        'Revisi hanya dapat diminta setelah penyedia mengirim hasil kerja.',
        409,
        'INVALID_STATE_TRANSITION'
      );
    }
    if ((order.revisi?.sisa_kesempatan ?? 0) <= 0) {
      throw new AppError(
        'Kuota revisi untuk pesanan ini sudah habis.',
        409,
        'REVISION_QUOTA_EXHAUSTED'
      );
    }

    const catatan = payload.catatan_revisi.trim();
    const updated = await ordersRepository.requestRevision(orderId, catatan);
    if (!updated) {
      // Status/kuota berubah di antara pengecekan dan update (permintaan ganda).
      throw new AppError(
        'Permintaan revisi tidak dapat diproses. Muat ulang pesanan lalu coba lagi.',
        409,
        'REVISION_CONFLICT'
      );
    }

    await ordersRepository.createMessage({
      orderId,
      senderId: user.user_id,
      isiPesan: `Permintaan revisi (${updated.revisi.telah_digunakan}/${updated.revisi.batas_maksimal}): ${catatan}`,
    });

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'ORDER_REVISION_REQUESTED',
      objekId: orderId,
      statusSebelum: 'completion_requested',
      statusSesudah: 'in_progress',
    });

    return updated;
  }

  async requestTimeExtension(orderId, user, payload) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    if (order.penyedia_id !== user.user_id) {
      throw new AppError(
        'Hanya penyedia jasa pada order ini yang dapat mengajukan tambahan waktu.',
        403,
        'FORBIDDEN_ROLE'
      );
    }
    if (order.status_kode !== 'in_progress') {
      throw new AppError(
        'Tambahan waktu hanya dapat diajukan saat pesanan sedang dikerjakan (in_progress).',
        409,
        'INVALID_STATE_TRANSITION'
      );
    }
    if (order.active_time_extension?.status_persetujuan === 'pending') {
      throw new AppError(
        'Masih ada pengajuan tambahan waktu yang menunggu keputusan pelanggan.',
        409,
        'EXTENSION_ALREADY_PENDING'
      );
    }

    const updated = await ordersRepository.createTimeExtension({
      orderId,
      pengajuId: user.user_id,
      tambahanJam: payload.tambahan_jam,
      alasan: payload.alasan,
    });

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: `TIME_EXTENSION_REQUESTED (+${payload.tambahan_jam}h)`,
      objekId: orderId,
      statusSebelum: order.status_kode,
      statusSesudah: order.status_kode,
    });

    return this.withOrderContext(updated, user.user_id);
  }

  async decideTimeExtension(orderId, user, { disetujui }) {
    const order = await ordersRepository.findById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    if (order.pelanggan_id !== user.user_id) {
      throw new AppError(
        'Hanya pelanggan pada order ini yang dapat menyetujui atau menolak tambahan waktu.',
        403,
        'FORBIDDEN_ROLE'
      );
    }

    const pendingExt = order.active_time_extension;
    if (!pendingExt || pendingExt.status_persetujuan !== 'pending') {
      throw new AppError(
        'Tidak ada pengajuan tambahan waktu yang sedang menunggu keputusan.',
        409,
        'NO_PENDING_EXTENSION'
      );
    }

    const updated = await ordersRepository.decideTimeExtension({
      orderId,
      extensionId: pendingExt.extension_id,
      tambahanJam: pendingExt.tambahan_jam,
      disetujui: Boolean(disetujui),
    });

    await ordersRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: disetujui
        ? `TIME_EXTENSION_APPROVED (+${pendingExt.tambahan_jam}h)`
        : 'TIME_EXTENSION_REJECTED',
      objekId: orderId,
      statusSebelum: order.status_kode,
      statusSesudah: order.status_kode,
    });

    return this.withOrderContext(updated, user.user_id);
  }
}

module.exports = new OrdersService();