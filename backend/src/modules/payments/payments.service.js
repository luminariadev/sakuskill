const paymentsRepository = require('./payments.repository');
const midtransClient = require('./midtrans.client');
const AppError = require('../../utils/AppError');

const PAYMENT_STATUS_LABEL = {
  pending: 'Menunggu',
  success: 'Berhasil',
  failed: 'Gagal',
};

class PaymentsService {
  assertParticipant(record, user) {
    const isAdmin = user.peran === 'Administrator';
    const isCustomer = record.pelanggan_id === user.user_id;
    const isProvider = record.penyedia_id === user.user_id;
    if (!isCustomer && !isProvider && !isAdmin) {
      throw new AppError(
        'Akses ditolak. Pengguna di luar transaksi tidak diizinkan mengakses data pembayaran ini.',
        403,
        'FORBIDDEN_NOT_PARTICIPANT'
      );
    }
    return { isCustomer, isProvider, isAdmin };
  }

  assertOnlyCustomer(record, user) {
    this.assertParticipant(record, user);
    if (record.pelanggan_id !== user.user_id) {
      throw new AppError(
        'Akses ditolak. Hanya Pelanggan terkait pada order ini yang dapat memulai atau menjalankan simulasi pembayaran.',
        403,
        'FORBIDDEN_ONLY_CUSTOMER'
      );
    }
  }

  async _assertPaymentDeadlineOpen(orderId, order) {
    const expiredNow = await paymentsRepository.expireOrderIfPaymentDeadlinePassed(orderId);
    if (
      expiredNow ||
      (order.status_kode === 'cancelled' &&
        String(order.alasan_pembatalan || '').includes('24 jam'))
    ) {
      throw new AppError(
        'Batas waktu pembayaran 24 jam telah berakhir sehingga pesanan dibatalkan otomatis.',
        400,
        'PAYMENT_DEADLINE_EXPIRED'
      );
    }
  }

  async initiatePayment(user, { order_id: orderId, metode_simulasi: metodeSimulasi, catatan }) {
    const order = await paymentsRepository.findOrderById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }

    this.assertOnlyCustomer(order, user);
    await this._assertPaymentDeadlineOpen(orderId, order);

    if (order.status_kode !== 'accepted') {
      throw new AppError(
        `Simulasi pembayaran hanya dapat dimulai ketika order berstatus 'accepted' (Disepakati). Status order saat ini: '${order.status_kode}'.`,
        400,
        'INVALID_ORDER_STATE_FOR_PAYMENT'
      );
    }

    const existing = await paymentsRepository.findByOrderId(orderId);
    if (existing && existing.status_kode === 'success') {
      throw new AppError(
        'Pembayaran untuk order ini sudah berstatus success (Berhasil) dan tidak dapat dibuat ulang.',
        409,
        'PAYMENT_ALREADY_SUCCESS'
      );
    }

    const shortId = order.order_id.split('-')[0].toUpperCase();
    const referensiSimulasi = `SIM-MVP-${shortId}-${Date.now()}`;

    const saved = await paymentsRepository.createOrResetPendingPayment({
      orderId: order.order_id,
      pelangganId: order.pelanggan_id,
      penyediaId: order.penyedia_id,
      metodeSimulasi: metodeSimulasi || 'SIMULASI_MVP',
      nominal: order.harga_kesepakatan,
      referensiSimulasi,
      catatanSimulasi:
        catatan ||
        'Sesi simulasi pembayaran MVP berhasil dibuat oleh backend dengan status pending.',
    });

    await paymentsRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'INITIATE_PAYMENT_SIMULATION_PENDING',
      objekId: saved.payment_id,
      statusSebelum: existing ? existing.status_kode : null,
      statusSesudah: 'pending',
    });

    return saved;
  }

  async payWithWallet(orderId, user) {
    const order = await paymentsRepository.findOrderById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertOnlyCustomer(order, user);
    await this._assertPaymentDeadlineOpen(orderId, order);

    if (order.status_kode !== 'accepted') {
      throw new AppError(
        `Pembayaran hanya dapat dilakukan saat pesanan berstatus 'Disepakati'. Status saat ini: '${order.status_pesanan}'.`,
        400,
        'INVALID_ORDER_STATE_FOR_PAYMENT'
      );
    }

    const shortId = order.order_id.split('-')[0].toUpperCase();
    const referensiSimulasi = `WALLET-${shortId}-${Date.now()}`;

    try {
      const result = await paymentsRepository.payOrderFromWallet({
        order,
        userId: user.user_id,
        referensiSimulasi,
      });

      await paymentsRepository.writeAuditLog({
        aktorId: user.user_id,
        aksi: 'PAY_WITH_WALLET_SUCCESS',
        objekId: result.payment.payment_id,
        statusSebelum: 'pending',
        statusSesudah: 'success',
      });

      return result;
    } catch (err) {
      if (err.statusCode) {
        throw new AppError(err.message, err.statusCode, err.code);
      }
      throw err;
    }
  }

  async createMidtransSnapForOrder(orderId, user) {
    const order = await paymentsRepository.findOrderById(orderId);
    if (!order) {
      throw new AppError('Data order tidak ditemukan.', 404, 'ORDER_NOT_FOUND');
    }
    this.assertOnlyCustomer(order, user);
    await this._assertPaymentDeadlineOpen(orderId, order);

    if (order.status_kode !== 'accepted') {
      throw new AppError(
        `Pembayaran Midtrans hanya dapat dimulai saat pesanan berstatus 'Disepakati'. Status saat ini: '${order.status_pesanan}'.`,
        400,
        'INVALID_ORDER_STATE_FOR_PAYMENT'
      );
    }

    const existing = await paymentsRepository.findByOrderId(orderId);
    if (existing && existing.status_kode === 'success') {
      throw new AppError(
        'Pesanan ini sudah berhasil dibayar sebelumnya.',
        409,
        'PAYMENT_ALREADY_SUCCESS'
      );
    }

    const shortId = order.order_id.split('-')[0].toUpperCase();
    const midtransOrderId = `SK-${shortId}-${Date.now()}`;

    let snap;
    try {
      snap = await midtransClient.createSnapTransaction({
        orderId: midtransOrderId,
        grossAmount: order.harga_kesepakatan,
        itemTitle: order.snapshot_judul,
        customer: {
          nama: order.nama_pelanggan || user.nama,
          email: order.email_pelanggan || user.email,
        },
      });
    } catch (err) {
      throw new AppError(
        `Gagal membuat sesi Midtrans Sandbox: ${err.message}`,
        502,
        'MIDTRANS_SNAP_ERROR'
      );
    }

    const saved = await paymentsRepository.createOrResetPendingPayment({
      orderId: order.order_id,
      pelangganId: order.pelanggan_id,
      penyediaId: order.penyedia_id,
      metodeSimulasi: 'MIDTRANS_SANDBOX',
      nominal: order.harga_kesepakatan,
      referensiSimulasi: midtransOrderId,
      catatanSimulasi: 'Menunggu penyelesaian pembayaran di Midtrans Sandbox.',
      midtransOrderId,
      midtransToken: snap.token,
      midtransRedirectUrl: snap.redirect_url,
    });

    await paymentsRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'MIDTRANS_SNAP_CREATED',
      objekId: saved.payment_id,
      statusSebelum: existing ? existing.status_kode : null,
      statusSesudah: 'pending',
    });

    return {
      ...saved,
      snap: {
        token: snap.token,
        redirect_url: snap.redirect_url,
        client_key: snap.client_key,
        is_sandbox: snap.is_sandbox,
        midtrans_order_id: midtransOrderId,
      },
    };
  }

  async checkMidtransOrderStatus(orderId, user) {
    const payment = await paymentsRepository.findByOrderId(orderId);
    if (!payment) {
      throw new AppError('Sesi pembayaran belum dibuat untuk pesanan ini.', 404, 'PAYMENT_NOT_FOUND');
    }
    this.assertParticipant(payment, user);

    if (payment.status_kode === 'success') {
      return { paid: true, transaction_status: 'settlement', payment };
    }

    const midId = payment.midtrans_order_id || payment.referensi_simulasi;
    if (!midId || !String(midId).startsWith('SK-')) {
      throw new AppError('Transaksi ini tidak memiliki referensi Midtrans Sandbox.', 400, 'NO_MIDTRANS_REF');
    }

    let statusResp;
    try {
      statusResp = await midtransClient.getTransactionStatus(midId);
    } catch (err) {
      throw new AppError(`Gagal memeriksa status Midtrans: ${err.message}`, 502, 'MIDTRANS_CHECK_ERROR');
    }

    const tx = statusResp.data || {};
    const txStatus = String(tx.transaction_status || '').toLowerCase();
    const fraudStatus = String(tx.fraud_status || '').toLowerCase();

    if (statusResp.httpStatus === 404 || tx.status_code === '404') {
      return {
        paid: false,
        transaction_status: 'pending',
        message: 'Pembayaran belum dipilih/diselesaikan di halaman Midtrans Sandbox.',
        payment,
      };
    }

    if (txStatus === 'settlement' || (txStatus === 'capture' && fraudStatus !== 'deny')) {
      const updated = await paymentsRepository.updateSimulationStatus(orderId, {
        statusKode: 'success',
        statusPembayaran: PAYMENT_STATUS_LABEL.success,
        catatanSimulasi: `Pembayaran Midtrans Sandbox terverifikasi (${tx.payment_type || txStatus}).`,
      });
      await paymentsRepository.writeAuditLog({
        aktorId: user.user_id,
        aksi: 'MIDTRANS_PAYMENT_SETTLED',
        objekId: payment.payment_id,
        statusSebelum: payment.status_kode,
        statusSesudah: 'success',
      });
      return { paid: true, transaction_status: txStatus, payment: updated };
    }

    if (txStatus === 'deny' || txStatus === 'cancel' || txStatus === 'expire') {
      const updated = await paymentsRepository.updateSimulationStatus(orderId, {
        statusKode: 'failed',
        statusPembayaran: PAYMENT_STATUS_LABEL.failed,
        catatanSimulasi: `Pembayaran Midtrans Sandbox berstatus ${txStatus}.`,
      });
      return { paid: false, transaction_status: txStatus, payment: updated };
    }

    return {
      paid: false,
      transaction_status: txStatus || 'pending',
      message: `Status Midtrans saat ini: ${txStatus || 'menunggu pembayaran'}.`,
      payment,
    };
  }

  async handleMidtransWebhook(payload) {
    const valid = midtransClient.verifySignature(payload || {});
    if (!valid) {
      throw new AppError('Invalid Midtrans signature key.', 403, 'INVALID_MIDTRANS_SIGNATURE');
    }

    const midtransOrderId = payload.order_id;
    const txStatus = String(payload.transaction_status || '').toLowerCase();
    const fraudStatus = String(payload.fraud_status || '').toLowerCase();

    const payment = await paymentsRepository.findByMidtransOrderId(midtransOrderId);
    if (!payment) {
      return { ignored: true, reason: 'Payment reference not found' };
    }

    if (txStatus === 'settlement' || (txStatus === 'capture' && fraudStatus !== 'deny')) {
      if (payment.status_kode !== 'success') {
        await paymentsRepository.updateSimulationStatus(payment.order_id, {
          statusKode: 'success',
          statusPembayaran: PAYMENT_STATUS_LABEL.success,
          catatanSimulasi: `Webhook Midtrans (${txStatus}): dana escrow berhasil diverifikasi.`,
        });
      }
    } else if (txStatus === 'deny' || txStatus === 'cancel' || txStatus === 'expire') {
      if (payment.status_kode === 'pending') {
        await paymentsRepository.updateSimulationStatus(payment.order_id, {
          statusKode: 'failed',
          statusPembayaran: PAYMENT_STATUS_LABEL.failed,
          catatanSimulasi: `Webhook Midtrans (${txStatus}): pembayaran dibatalkan atau kedaluwarsa.`,
        });
      }
    }

    return { processed: true, order_id: payment.order_id, transaction_status: txStatus };
  }

  async getWalletSummary(userId) {
    return paymentsRepository.getWalletSummary(userId);
  }

  async withdrawWallet(userId, { nominal, method_label, destination_account }) {
    try {
      const res = await paymentsRepository.withdrawFromWallet({
        userId,
        nominal,
        methodLabel: method_label,
        destinationAccount: destination_account,
      });
      return res;
    } catch (err) {
      if (err.statusCode) {
        throw new AppError(err.message, err.statusCode, err.code);
      }
      throw err;
    }
  }

  async createTopupMidtransSnap(user, nominal) {
    const shortUid = String(user.user_id || '').slice(0, 8).toUpperCase();
    const midtransOrderId = `SK-TOPUP-${shortUid}-${Date.now()}`;
    try {
      const snap = await midtransClient.createSnapTransaction({
        orderId: midtransOrderId,
        grossAmount: nominal,
        itemTitle: `Top Up Saldo SakuSkill Rp ${Number(nominal).toLocaleString('id-ID')}`,
        customer: { nama: user.nama, email: user.email },
      });
      return {
        midtrans_order_id: midtransOrderId,
        nominal: Number(nominal),
        snap_token: snap.token,
        redirect_url: snap.redirect_url,
        client_key: snap.client_key,
        is_sandbox: snap.is_sandbox,
      };
    } catch (err) {
      // Detail teknis hanya ke log server; pengguna tidak perlu tahu nama env.
      console.error('[TOPUP] Midtrans gagal:', err.message);
      if (/belum dikonfigurasi/i.test(err.message)) {
        throw new AppError(
          'Isi saldo lewat pembayaran online belum aktif di server ini. Gunakan saldo uji yang tersedia.',
          503,
          'TOPUP_UNAVAILABLE'
        );
      }
      throw new AppError(
        'Pembayaran isi saldo gagal dibuat. Coba lagi beberapa saat lagi.',
        502,
        'MIDTRANS_SNAP_ERROR'
      );
    }
  }

  async confirmTopupMidtrans(user, { midtrans_order_id: midId }) {
    // Order ID dibentuk di createTopupMidtransSnap; hanya pemiliknya yang boleh
    // mengklaim saldo, supaya ID milik orang lain tidak bisa dipakai.
    const shortUid = String(user.user_id || '').slice(0, 8).toUpperCase();
    if (!String(midId || '').startsWith(`SK-TOPUP-${shortUid}-`)) {
      throw new AppError('Transaksi top up tidak ditemukan.', 404, 'TOPUP_NOT_FOUND');
    }
    let statusResp;
    try {
      statusResp = await midtransClient.getTransactionStatus(midId);
    } catch (err) {
      throw new AppError(`Gagal mengecek status Top Up Midtrans: ${err.message}`, 502, 'MIDTRANS_CHECK_ERROR');
    }

    const tx = statusResp.data || {};
    const txStatus = String(tx.transaction_status || '').toLowerCase();
    const fraudStatus = String(tx.fraud_status || '').toLowerCase();
    const grossAmount = Math.round(Number(tx.gross_amount) || 0);

    if (statusResp.httpStatus === 404 || tx.status_code === '404') {
      return { paid: false, transaction_status: 'pending', saldo_dompet: null };
    }

    if ((txStatus === 'settlement' || (txStatus === 'capture' && fraudStatus !== 'deny')) && grossAmount > 0) {
      const res = await paymentsRepository.creditWalletTopup({
        userId: user.user_id,
        nominal: grossAmount,
        referensi: midId,
        catatan: `Top Up via Midtrans Sandbox (${tx.payment_type || txStatus})`,
      });
      return { paid: true, transaction_status: txStatus, ...res };
    }

    return { paid: false, transaction_status: txStatus || 'pending', saldo_dompet: null };
  }

  async simulateSuccess(orderId, user, payload = {}) {
    const payment = await paymentsRepository.findByOrderId(orderId);
    if (!payment) {
      throw new AppError(
        'Record payment belum ditemukan. Panggil POST /api/v1/payments terlebih dahulu untuk memulai sesi pending.',
        404,
        'PAYMENT_NOT_FOUND'
      );
    }

    this.assertOnlyCustomer(payment, user);

    if (payment.status_kode !== 'pending') {
      throw new AppError(
        `Transisi pembayaran ilegal: simulasi pending -> success hanya dapat dijalankan dari status 'pending' (status saat ini: '${payment.status_kode}').`,
        400,
        'INVALID_PAYMENT_TRANSITION'
      );
    }

    const updated = await paymentsRepository.updateSimulationStatus(orderId, {
      statusKode: 'success',
      statusPembayaran: PAYMENT_STATUS_LABEL.success,
      catatanSimulasi:
        payload.catatan ||
        'Simulasi pembayaran berhasil (pending -> success). Order kini diizinkan lanjut ke tahap in_progress oleh penyedia.',
    });

    await paymentsRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'SIMULATE_PAYMENT_SUCCESS',
      objekId: payment.payment_id,
      statusSebelum: 'pending',
      statusSesudah: 'success',
    });

    return updated;
  }

  async simulateFailed(orderId, user, payload = {}) {
    const payment = await paymentsRepository.findByOrderId(orderId);
    if (!payment) {
      throw new AppError(
        'Record payment belum ditemukan. Panggil POST /api/v1/payments terlebih dahulu untuk memulai sesi pending.',
        404,
        'PAYMENT_NOT_FOUND'
      );
    }

    this.assertOnlyCustomer(payment, user);

    if (payment.status_kode !== 'pending') {
      throw new AppError(
        `Transisi pembayaran ilegal: simulasi pending -> failed hanya dapat dijalankan dari status 'pending' (status saat ini: '${payment.status_kode}').`,
        400,
        'INVALID_PAYMENT_TRANSITION'
      );
    }

    const updated = await paymentsRepository.updateSimulationStatus(orderId, {
      statusKode: 'failed',
      statusPembayaran: PAYMENT_STATUS_LABEL.failed,
      catatanSimulasi:
        payload.alasan_gagal ||
        payload.catatan ||
        'Simulasi pembayaran gagal (pending -> failed). Order tertahan dan tidak dapat masuk ke in_progress.',
    });

    await paymentsRepository.writeAuditLog({
      aktorId: user.user_id,
      aksi: 'SIMULATE_PAYMENT_FAILED',
      objekId: payment.payment_id,
      statusSebelum: 'pending',
      statusSesudah: 'failed',
    });

    return updated;
  }

  async getPaymentByOrder(orderId, user) {
    const payment = await paymentsRepository.findByOrderId(orderId);
    if (!payment) {
      throw new AppError('Record payment belum ditemukan untuk order ini.', 404, 'PAYMENT_NOT_FOUND');
    }
    this.assertParticipant(payment, user);
    return payment;
  }

  async listMyPayments(userId) {
    return paymentsRepository.listByUser(userId);
  }
}

module.exports = new PaymentsService();
