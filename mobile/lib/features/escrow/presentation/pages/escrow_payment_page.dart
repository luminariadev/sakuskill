import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/demo/demo_data.dart';
import '../../../../core/di/app_dependencies.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/state/account_finance_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/saku_buttons.dart';
import '../../../../core/widgets/saku_screen.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../../core/widgets/saku_transaction.dart';
import '../../../auth/data/auth_session.dart';
import '../../data/datasources/escrow_remote_data_source.dart';
import '../../data/models/escrow_order_model.dart';
import '../../data/models/escrow_payment_model.dart';
import '../widgets/cancel_order_sheet.dart';

/// Figma "14 · Pembayaran escrow" (simulasi — tidak ada uang sungguhan).
class EscrowPaymentPage extends StatefulWidget {
  const EscrowPaymentPage({super.key, this.order});

  final EscrowOrderModel? order;

  @override
  State<EscrowPaymentPage> createState() => _EscrowPaymentPageState();
}

class _EscrowPaymentPageState extends State<EscrowPaymentPage> {
  int _method = 0; // 0 = Saldo Dompet SakuSkill · 1 = Midtrans Sandbox Snap
  bool _processing = false;
  bool _walletSynced = false;
  bool _showDemoSim = false;
  EscrowOrderModel? _overrideOrder;
  EscrowPaymentModel? _pendingMidtrans;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_walletSynced && !AppConfig.useMockData) {
      _walletSynced = true;
      final order = _resolveOrder(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final repo = AppScope.of(context).escrowRepository;
        unawaited(AccountFinanceStore.instance.refreshLive(escrowRepository: repo));
        if (order != null && order.orderId.isNotEmpty) {
          unawaited(_syncLatestOrder(order.orderId));
        }
      });
    }
  }

  Future<void> _syncLatestOrder(String orderId) async {
    try {
      final res =
          await AppScope.of(context).escrowRepository.fetchOrderDetail(orderId);
      if (!mounted || res.isFallback) return;
      setState(() => _overrideOrder = res.data);
    } catch (_) {}
  }

  EscrowOrderModel? _resolveOrder(BuildContext context) {
    if (_overrideOrder != null) return _overrideOrder;
    if (widget.order != null) return widget.order;
    final args = ModalRoute.of(context)?.settings.arguments;
    return args is EscrowOrderModel ? args : null;
  }

  Future<void> _openSnapUrl(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!opened) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _handlePrimaryPay(EscrowOrderModel? currentOrder) async {
    if (_processing) return;
    if (AppConfig.useMockData) {
      await _processPaymentSimulation(currentOrder, isSuccess: true);
      return;
    }
    if (_method == 0) {
      await _payWithWallet(currentOrder);
    } else if (_pendingMidtrans != null) {
      await _checkMidtransPayment(currentOrder);
    } else {
      await _startMidtransSnap(currentOrder);
    }
  }

  Future<void> _payWithWallet(EscrowOrderModel? currentOrder) async {
    if (_processing || currentOrder == null) return;
    setState(() => _processing = true);
    SakuMotion.tick();
    final repo = AppScope.of(context).escrowRepository;

    try {
      final payRes = await repo.payWithWallet(currentOrder.orderId);
      AccountFinanceStore.instance.applyWalletBalance(
        payRes.data.saldoDompetTerbaru?.round(),
      );
      final detailResult = await repo.fetchOrderDetail(currentOrder.orderId);
      final updatedOrder = detailResult.isFallback
          ? currentOrder.copyWith(
              paymentStatusKode: payRes.data.statusKode,
              bolehLanjutInProgress: true,
              statusEscrow: 'Dana Ditahan (Saldo Dompet)',
            )
          : detailResult.data;

      unawaited(AccountFinanceStore.instance.refreshLive(escrowRepository: repo));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pembayaran via Saldo Dompet berhasil (${payRes.data.referensiSimulasi})! Dana ditahan aman sampai pekerjaan selesai.',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.tracking,
        arguments: updatedOrder,
      );
    } on EscrowException catch (e) {
      if (!mounted) return;
      if (e.code == 'PAYMENT_ALREADY_SUCCESS') {
        unawaited(_syncLatestOrder(currentOrder.orderId));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Gagal memproses pembayaran dompet.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _startMidtransSnap(EscrowOrderModel? currentOrder) async {
    if (_processing || currentOrder == null) return;
    setState(() => _processing = true);
    SakuMotion.tick();
    final repo = AppScope.of(context).escrowRepository;

    try {
      final snapRes = await repo.createMidtransSnap(currentOrder.orderId);
      if (!mounted) return;
      setState(() => _pendingMidtrans = snapRes.data);

      final url = snapRes.data.midtransRedirectUrl ?? '';
      if (url.isNotEmpty) {
        await _openSnapUrl(url);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Halaman pembayaran dibuka. Setelah membayar, cek status di sini.'),
          ),
        );
      }
    } on EscrowException catch (e) {
      if (!mounted) return;
      if (e.code == 'PAYMENT_ALREADY_SUCCESS') {
        unawaited(_syncLatestOrder(currentOrder.orderId));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Halaman pembayaran gagal dibuka. Coba lagi.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _checkMidtransPayment(EscrowOrderModel? currentOrder) async {
    if (_processing || currentOrder == null) return;
    setState(() => _processing = true);
    SakuMotion.tick();
    final repo = AppScope.of(context).escrowRepository;

    try {
      final checkRes = await repo.checkMidtransStatus(currentOrder.orderId);
      if (!mounted) return;
      if (checkRes.data.paid) {
        final detailResult = await repo.fetchOrderDetail(currentOrder.orderId);
        final updatedOrder = detailResult.isFallback
            ? currentOrder.copyWith(
                paymentStatusKode: 'success',
                bolehLanjutInProgress: true,
                statusEscrow: 'Dana Ditahan',
              )
            : detailResult.data;
        unawaited(
          AccountFinanceStore.instance.refreshLive(escrowRepository: repo),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Pembayaran berhasil! Penyedia kini bisa mulai mengerjakan.',
            ),
            backgroundColor: Colors.green.shade700,
          ),
        );
        Navigator.of(context).pushReplacementNamed(
          AppRoutes.tracking,
          arguments: updatedOrder,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(checkRes.data.message)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Status pembayaran gagal diperiksa. Coba lagi.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  /// Menjalankan alur resmi API v1.3:
  /// 1. POST /api/v1/payments -> status: pending
  /// 2. POST /api/v1/payments/:orderId/simulate-success (atau simulate-failed)
  /// 3. Ambil detail order terbaru dari server agar status_kode & paymentStatusKode sinkron.
  Future<void> _processPaymentSimulation(
    EscrowOrderModel? currentOrder, {
    required bool isSuccess,
  }) async {
    if (_processing) return;

    final orderId = currentOrder?.orderId ?? '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d';
    setState(() => _processing = true);
    SakuMotion.tick();

    final repo = AppScope.of(context).escrowRepository;

    try {
      // Langkah 1: Inisiasi (atau reset) record pembayaran di backend -> status "pending"
      await repo.startPayment(orderId);

      // Langkah 2: Jalankan simulasi sukses atau gagal
      final simResult = await repo.simulatePayment(
        orderId,
        berhasil: isSuccess,
        alasanGagal: isSuccess
            ? null
            : 'Simulasi saldo tidak mencukupi untuk demonstrasi alur gagal.',
      );

      // Langkah 3: Tarik ulang detail order terbaru dari server
      final detailResult = await repo.fetchOrderDetail(orderId);
      final updatedOrder = detailResult.isFallback
          ? (currentOrder ?? detailResult.data).copyWith(
              statusPesanan: 'Dikerjakan',
              statusKode: 'in_progress',
              paymentStatusKode: simResult.data.statusKode,
              bolehLanjutInProgress: simResult.data.bolehLanjutInProgress,
              statusEscrow: isSuccess
                  ? 'Dana Ditahan (Simulasi)'
                  : 'Pembayaran Gagal (Simulasi)',
            )
          : detailResult.data;

      if (!mounted) return;

      if (isSuccess) {
        unawaited(
          AccountFinanceStore.instance.refreshLive(escrowRepository: repo),
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pembayaran simulasi berhasil (${simResult.data.referensiSimulasi})! '
              'Menunggu penyedia memulai pengerjaan.',
            ),
            backgroundColor: Colors.green.shade700,
          ),
        );

        Navigator.of(context).pushReplacementNamed(
          AppRoutes.tracking,
          arguments: updatedOrder,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Simulasi Pembayaran GAGAL. Order tertahan di status Disepakati '
              'dan penyedia belum bisa memulai pekerjaan.',
            ),
            backgroundColor: Colors.orange.shade800,
          ),
        );
      }
    } on EscrowException catch (e) {
      if (!mounted) return;
      String errorMessage = e.message;
      if (e.code == 'INVALID_ORDER_STATE_FOR_PAYMENT') {
        errorMessage =
            'Pesanan harus disetujui penyedia terlebih dahulu sebelum dibayar.';
      } else if (e.code == 'PAYMENT_DEADLINE_EXPIRED') {
        errorMessage =
            'Batas waktu pembayaran 24 jam telah berakhir dan pesanan dibatalkan otomatis.';
      } else if (e.code == 'FORBIDDEN_ONLY_CUSTOMER') {
        errorMessage =
            'Hanya pelanggan yang membuat pesanan yang dapat melakukan pembayaran.';
      } else if (e.code == 'PAYMENT_ALREADY_SUCCESS') {
        errorMessage = 'Pesanan ini sudah berhasil dibayar sebelumnya.';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Gagal memproses pembayaran.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const demo = DemoData.order;
    final currentOrder = _resolveOrder(context);

    final orderCode = currentOrder?.kodePesanan ?? '#SK-2026-091';
    final serviceTitle =
        currentOrder?.judulLayanan ?? 'Desain Spanduk Katering Berkah';
    final rawAmount = currentOrder?.harga ?? demo.amount;
    final amount = formatRupiah(rawAmount);
    final providerName = currentOrder?.opponentDisplayName(
          AuthSession.instance.userId,
          'Mitra',
        ).split(' ').first ??
        'Mitra';

    final bool isProviderRole =
        currentOrder?.isCurrentUserProvider(AuthSession.instance.userId) ??
            false;

    if (isProviderRole && !AppConfig.useMockData) {
      return SakuScreen(
        background: AppColors.canvasLight,
        showBack: true,
        children: [
          const PageHeader('Pembayaran\nRekening Bersama'),
          Text(
            orderCode,
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          SakuCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  serviceTitle,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 21 / 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                AmountRow('Nilai Proyek yang Akan Anda Terima', amount, total: true),
              ],
            ),
          ),
          const InfoBox(
            text:
                'Anda berperan sebagai Penyedia Jasa pada pesanan ini. Pelanggan '
                'yang melakukan pembayaran & penguncian dana ke Rekening Bersama. '
                'Dana akan otomatis diteruskan ke saldo Anda setelah pekerjaan disetujui pelanggan.',
            tone: SakuTone.escrow,
            fontWeight: FontWeight.w500,
          ),
          SakuButton(
            key: const Key('payment-provider-back'),
            label: 'Kembali ke Detail Pesanan',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    final bool isAlreadyPaid = !AppConfig.useMockData &&
        currentOrder != null &&
        (currentOrder.bolehLanjutInProgress ||
            currentOrder.paymentStatusKode?.toLowerCase() == 'success');

    if (isAlreadyPaid) {
      return SakuScreen(
        background: AppColors.canvasLight,
        showBack: true,
        children: [
          const PageHeader('Pembayaran\nRekening Bersama'),
          Text(
            orderCode,
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          InfoBox(
            key: const Key('payment-already-paid'),
            text:
                '✓ Pembayaran ($amount) untuk pesanan ini sudah lunas dan diamankan di Rekening Bersama Escrow.',
            tone: SakuTone.success,
            fontWeight: FontWeight.w600,
          ),
          SakuButton(
            label: 'Lihat Status Pesanan',
            onPressed: () => Navigator.of(context).pushReplacementNamed(
              AppRoutes.tracking,
              arguments: currentOrder,
            ),
          ),
        ],
      );
    }

    final bool isClosedOrExpired = !AppConfig.useMockData &&
        currentOrder != null &&
        (currentOrder.isPaymentExpired ||
            currentOrder.statusKode.toLowerCase() == 'cancelled' ||
            currentOrder.statusKode.toLowerCase() == 'rejected');

    if (isClosedOrExpired) {
      return SakuScreen(
        background: AppColors.canvasLight,
        showBack: true,
        children: [
          const PageHeader('Pembayaran\nRekening Bersama'),
          Text(
            orderCode,
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          InfoBox(
            key: const Key('payment-expired-banner'),
            text: currentOrder.isPaymentExpired
                ? 'Batas waktu pembayaran 24 jam telah berakhir sehingga pesanan ini dibatalkan otomatis.'
                : 'Pesanan berstatus "${currentOrder.statusPesanan}" dan tidak dapat dibayar lagi.',
            tone: SakuTone.danger,
            fontWeight: FontWeight.w600,
          ),
          SakuButton(
            label: 'Kembali',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    return SakuScreen(
      background: AppColors.canvasLight,
      showBack: true,
      children: [
        const PageHeader('Pembayaran\nRekening Bersama'),
        Text(
          orderCode,
          style: AppTypography.mono.copyWith(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        if (!AppConfig.useMockData &&
            currentOrder != null &&
            currentOrder.batasPembayaran != null)
          InfoBox(
            text:
                'Sisa waktu pembayaran: ${formatPaymentCountdown(currentOrder.detikSisaBayar, currentOrder.batasPembayaran)} '
                '(pesanan otomatis batal jika melewati 24 jam).',
            tone: SakuTone.escrow,
            fontWeight: FontWeight.w500,
          ),
        SakuCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(
                serviceTitle,
                style: const TextStyle(
                  fontSize: 15,
                  height: 21 / 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              AmountRow('Harga jasa', amount),
              const AmountRow('Biaya Layanan SakuSkill', 'Rp 0'),
              const Text(
                'Gratis (Simulasi)',
                style: TextStyle(
                  fontSize: 11,
                  height: 15 / 11,
                  color: AppColors.primary,
                ),
              ),
              AmountRow('Total Bayar', amount, total: true),
            ],
          ),
        ),
        const Text(
          'Pilih Metode Pembayaran',
          style: TextStyle(
            fontSize: 16,
            height: 22 / 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        ListenableBuilder(
          listenable: AccountFinanceStore.instance,
          builder: (context, _) {
            final avail = AccountFinanceStore.instance.availableBalance;
            final cukup = avail >= rawAmount;
            return SelectableOption(
              title: 'Saldo Dompet SakuSkill',
              subtitle: cukup
                  ? 'Tersedia ${formatRupiah(avail)} · Bayar instan tanpa biaya admin'
                  : 'Saldo ${formatRupiah(avail)} (kurang ${formatRupiah(rawAmount - avail)})',
              selected: _method == 0,
              onTap: () => setState(() => _method = 0),
            );
          },
        ),
        SelectableOption(
          title: 'QRIS / Virtual Account / GoPay',
          subtitle: 'Bayar lewat halaman pembayaran online (uji coba, tanpa uang asli)',
          selected: _method == 1,
          onTap: () => setState(() => _method = 1),
        ),
        if (_method == 1 && _pendingMidtrans != null)
          SakuCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  'Menunggu Pembayaran · ${_pendingMidtrans!.midtransOrderId ?? ''}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Text(
                  'Selesaikan pembayaran di halaman pembayaran (mis. GoPay / QRIS / BCA VA), lalu tekan Cek Status Pembayaran.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                Row(
                  children: [
                    Expanded(
                      child: SakuButton(
                        label: 'Buka Halaman Pembayaran',
                        variant: SakuButtonVariant.outline,
                        onPressed: _processing
                            ? null
                            : () => _openSnapUrl(
                                _pendingMidtrans!.midtransRedirectUrl ?? '',
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SakuButton(
                        label: 'Cek Status',
                        onPressed: _processing
                            ? null
                            : () => _checkMidtransPayment(currentOrder),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        InfoBox(
          text:
              'REKENING BERSAMA: Dana aman ditahan sistem dan hanya dilepas '
              'ke $providerName setelah Anda memeriksa dan menyetujui hasil pekerjaan.',
          tone: SakuTone.escrow,
          fontWeight: FontWeight.w500,
        ),
        SakuButton(
          key: const Key('payment-submit'),
          label: _processing
              ? 'Memproses Pembayaran...'
              : (_method == 1 && _pendingMidtrans != null
                  ? 'Saya Sudah Bayar · Cek Status'
                  : (_method == 1
                      ? 'Bayar Online ($amount)'
                      : 'Bayar dengan Saldo Dompet ($amount)')),
          onPressed: _processing ? null : () => _handlePrimaryPay(currentOrder),
        ),
        TextButton(
          onPressed: () => setState(() => _showDemoSim = !_showDemoSim),
          child: Text(
            _showDemoSim
                ? 'Sembunyikan Opsi Demo Cepat'
                : 'Opsi Demo Cepat (Simulasi Tanpa Gateway)',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
        if (_showDemoSim) ...[
          SakuButton(
            label: 'Simulasi Pembayaran Berhasil (Demo)',
            variant: SakuButtonVariant.outline,
            onPressed: _processing
                ? null
                : () => _processPaymentSimulation(currentOrder, isSuccess: true),
          ),
          OutlinedButton(
            onPressed: _processing
                ? null
                : () =>
                    _processPaymentSimulation(currentOrder, isSuccess: false),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade700,
              side: BorderSide(color: Colors.red.shade300),
              minimumSize: const Size.fromHeight(44),
            ),
            child: const Text('Uji Simulasi Pembayaran Gagal (Demo)'),
          ),
        ],
      ],
    );
  }
}