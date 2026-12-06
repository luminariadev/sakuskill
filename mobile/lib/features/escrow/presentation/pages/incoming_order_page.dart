import 'dart:async';

import 'package:flutter/material.dart';

import 'escrow_payment_page.dart';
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
import '../../../../core/widgets/saku_form.dart';
import '../../../../core/widgets/saku_screen.dart';
import '../../../../core/widgets/saku_sheets.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../auth/data/auth_session.dart';
import '../../data/datasources/escrow_remote_data_source.dart';
import '../../data/models/escrow_order_model.dart';

/// Figma "12 · Pesanan masuk" (sisi penyedia) + "12B · Tolak pesanan"
/// serta status menunggu / lanjut bayar / batalkan pesanan (sisi pelanggan).
class IncomingOrderPage extends StatefulWidget {
  const IncomingOrderPage({super.key, this.order, this.isProviderView});

  final EscrowOrderModel? order;
  final bool? isProviderView;

  @override
  State<IncomingOrderPage> createState() => _IncomingOrderPageState();
}

class _IncomingOrderPageState extends State<IncomingOrderPage> {
  bool _processing = false;
  bool _initialSynced = false;
  EscrowOrderModel? _refreshedOrder;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialSynced || AppConfig.useMockData) return;
    _initialSynced = true;
    final order = _resolveOrder(context);
    if (order != null && order.orderId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshOrder(order, silent: true);
      });
    }
  }

  EscrowOrderModel? _resolveOrder(BuildContext context) {
    if (_refreshedOrder != null) return _refreshedOrder;
    if (widget.order != null) return widget.order;
    final args = ModalRoute.of(context)?.settings.arguments;
    return args is EscrowOrderModel ? args : null;
  }

  /// GET /api/v1/orders/:id — menyegarkan status terbaru pesanan dari backend
  Future<void> _refreshOrder(
    EscrowOrderModel? currentOrder, {
    bool silent = false,
  }) async {
    if (_processing || currentOrder == null || currentOrder.orderId.isEmpty) {
      return;
    }
    if (!silent) setState(() => _processing = true);
    try {
      final res = await AppScope.of(context)
          .escrowRepository
          .fetchOrderDetail(currentOrder.orderId);
      if (!mounted) return;
      if (!res.isFallback) {
        setState(() => _refreshedOrder = res.data);
      }
    } on EscrowException catch (e) {
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } catch (e) {
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Gagal menyegarkan status pesanan. Periksa koneksi Anda.',
            ),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted && !silent) setState(() => _processing = false);
    }
  }

  /// POST /api/v1/orders/:id/start-work
  Future<void> _startWork(EscrowOrderModel currentOrder) async {
    if (_processing) return;
    SakuMotion.tick();
    setState(() => _processing = true);
    final repo = AppScope.of(context).escrowRepository;

    try {
      final result = await repo.startWork(currentOrder.orderId);
      unawaited(AccountFinanceStore.instance.refreshLive(escrowRepository: repo));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pengerjaan dimulai! Anda kini berada di Ruang Proyek.'),
          backgroundColor: Colors.green.shade700,
        ),
      );
      Navigator.of(context)
          .pushReplacementNamed(AppRoutes.tracking, arguments: result.data);
    } on EscrowException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red.shade700),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Gagal memulai pekerjaan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  /// POST /api/v1/orders/:id/accept
  Future<void> _accept(EscrowOrderModel? currentOrder) async {
    if (_processing) return;
    SakuMotion.tick();

    if (currentOrder == null || currentOrder.orderId.isEmpty) {
      Navigator.of(context)
          .pushReplacementNamed(AppRoutes.orderChat, arguments: currentOrder);
      return;
    }

    setState(() => _processing = true);
    final repo = AppScope.of(context).escrowRepository;

    try {
      final result = await repo.acceptOrder(currentOrder.orderId);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Pesanan disetujui! Status berubah menjadi Disepakati (Menunggu Pembayaran).',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );

      Navigator.of(context)
          .pushReplacementNamed(AppRoutes.orderChat, arguments: result.data);
    } on EscrowException catch (e) {
      if (!mounted) return;
      final pesan = e.code == 'INVALID_STATE_TRANSITION'
          ? 'Pesanan ini sudah diproses sebelumnya.'
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(pesan), backgroundColor: Colors.red.shade700),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Gagal menyetujui pesanan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  /// POST /api/v1/orders/:id/reject
  Future<void> _reject(
    EscrowOrderModel? currentOrder,
    String clientName,
  ) async {
    if (_processing) return;

    final reasonText = await showSakuSheet<String>(
      context,
      builder: (_) => _RejectSheet(clientName: clientName),
    );

    if (reasonText == null || !mounted) return;

    if (currentOrder == null || currentOrder.orderId.isEmpty) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Pesanan ditolak. $clientName sudah diberi tahu.'),
        ),
      );
      return;
    }

    setState(() => _processing = true);
    final repo = AppScope.of(context).escrowRepository;

    try {
      await repo.rejectOrder(currentOrder.orderId, alasan: reasonText);
      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Pesanan resmi ditolak. $clientName sudah diberi tahu.',
          ),
        ),
      );
    } on EscrowException catch (e) {
      if (!mounted) return;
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
            friendlyErrorMessage(e, fallback: 'Gagal menolak pesanan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  /// POST /api/v1/orders/:id/cancel (FR-40: pembatalan sebelum pembayaran terverifikasi)
  Future<void> _cancelOrder(EscrowOrderModel? currentOrder) async {
    if (_processing || currentOrder == null || currentOrder.orderId.isEmpty) {
      return;
    }

    final reasonText = await showSakuSheet<String>(
      context,
      builder: (_) => const _CancelSheet(),
    );

    if (reasonText == null || !mounted) return;

    setState(() => _processing = true);
    final repo = AppScope.of(context).escrowRepository;

    try {
      await repo.cancelOrder(currentOrder.orderId, alasan: reasonText);
      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'Pesanan berhasil dibatalkan (Status: Dibatalkan).',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } on EscrowException catch (e) {
      if (!mounted) return;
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
            friendlyErrorMessage(e, fallback: 'Gagal membatalkan pesanan.'),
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
    if (currentOrder == null && !AppConfig.useMockData) {
      return SakuScreen(
        background: AppColors.canvasLight,
        showBack: true,
        children: [
          const PageHeader('Pesanan Masuk'),
          const InfoBox(
            text:
                'Belum ada pesanan masuk saat ini. Pastikan layanan Anda berstatus Aktif agar mudah ditemukan calon klien.',
            tone: SakuTone.neutral,
            fontWeight: FontWeight.w500,
          ),
          SakuButton(
            label: 'Kelola Jasa Saya',
            onPressed: () => Navigator.of(context)
                .pushReplacementNamed(AppRoutes.myServices),
          ),
        ],
      );
    }

    final session = AuthSession.instance;

    // Tentukan apakah pengguna aktif adalah Penyedia Jasa pada pesanan ini
    final bool isProviderRole = widget.isProviderView ??
        (currentOrder?.isCurrentUserProvider() ??
            (session.isLoggedIn ? session.isProvider : true));

    final statusKode = (currentOrder?.statusKode ?? 'submitted').toLowerCase();
    final isSubmitted =
        statusKode == 'requested' ||
        statusKode == 'submitted' ||
        statusKode == 'diajukan';
    final isAccepted = statusKode == 'accepted' || statusKode == 'disepakati';
    final isPaid = currentOrder?.bolehLanjutInProgress ?? false;
    final canCancelPrePayment = !isPaid &&
        (statusKode == 'requested' ||
            statusKode == 'submitted' ||
            statusKode == 'diajukan' ||
            statusKode == 'negotiating' ||
            statusKode == 'accepted' ||
            statusKode == 'disepakati');

    final orderCode = currentOrder?.kodePesanan ?? '#SK-2026-091';
    final serviceTitle =
        currentOrder?.judulLayanan ?? 'Desain Spanduk Toko Ukuran 3×1 m';
    final amount = currentOrder?.harga ?? demo.amount;
    final deadlineDays = currentOrder?.detikTersisa != null
        ? (currentOrder!.detikTersisa! / 86400).ceil().clamp(1, 365)
        : demo.deadlineDays;

    final rawBrief =
        currentOrder?.catatanBrief ?? currentOrder?.deskripsiBrief ?? '';
    final briefNote = rawBrief.trim().isNotEmpty
        ? rawBrief.trim()
        : (currentOrder == null
            ? 'Warna cerah, lampiran foto menu ayam bakar.'
            : 'Tidak ada catatan tambahan pada brief.');

    final rawAttachment = currentOrder?.lampiranKlien ?? '';
    final attachment = rawAttachment.trim().isNotEmpty
        ? rawAttachment.trim()
        : (currentOrder == null ? 'Foto_Ayam_Bakar.jpg' : null);

    final counterpartyName = currentOrder?.opponentDisplayName(
          session.userId,
          isProviderRole ? 'Pelanggan SakuSkill' : 'Penyedia Jasa',
        ) ??
        'Dimas (Katering Berkah Cibiru)';
    final counterpartyShortName = counterpartyName.split(' ').first;

    return SakuScreen(
      background: AppColors.canvasLight,
      showBack: true,
      children: [
        PageHeader(
          isProviderRole
              ? 'Pesanan Baru Masuk'
              : (isSubmitted
                  ? 'Menunggu Konfirmasi Penyedia'
                  : 'Detail Pengajuan Pesanan'),
        ),
        Text(
          orderCode,
          style: AppTypography.mono.copyWith(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        InfoBox(
          text:
              '${(currentOrder?.statusPesanan ?? 'PESANAN BARU').toUpperCase()} · ${isAccepted ? (isPaid ? 'PEMBAYARAN LUNAS · SIAP DIKERJAKAN' : 'SIAP PEMBAYARAN ESCROW') : 'MENUNGGU RESPONS'}',
          tone: (isAccepted && isPaid) ? SakuTone.success : SakuTone.escrow,
          fontWeight: FontWeight.w500,
        ),
        SakuCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              PersonRow(
                name: counterpartyName,
                subtitle: currentOrder != null
                    ? '${currentOrder.opponentRoleLabel()} · $orderCode'
                    : (isProviderRole
                        ? 'Pelanggan · Cibiru, Bandung'
                        : 'Penyedia Jasa · Cibiru, Bandung'),
              ),
              Text(
                serviceTitle,
                style: const TextStyle(
                  fontSize: 20,
                  height: 28 / 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                formatRupiah(amount),
                style: const TextStyle(
                  fontSize: 24,
                  height: 34 / 24,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
              Text(
                'Tenggat: $deadlineDays Hari',
                style: const TextStyle(
                  fontSize: 13,
                  height: 18 / 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const Text(
                'CATATAN BRIEF',
                style: TextStyle(
                  fontSize: 10,
                  height: 14 / 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                briefNote,
                style: const TextStyle(
                  fontSize: 14,
                  height: 20 / 14,
                  color: AppColors.textPrimary,
                ),
              ),
              if (attachment != null)
                InfoBox(
                  text: 'Lampiran · $attachment',
                  tone: SakuTone.neutral,
                  fontWeight: FontWeight.w500,
                ),
            ],
          ),
        ),
        if (isProviderRole &&
            currentOrder != null &&
            currentOrder.orderId.isNotEmpty)
          SakuButton(
            key: const Key('order-open-chat'),
            label: 'Buka Chat dengan $counterpartyShortName',
            variant: SakuButtonVariant.outline,
            onPressed: () => Navigator.of(context)
                .pushNamed(AppRoutes.orderChat, arguments: currentOrder),
          ),
        if (isProviderRole) ...[
          if (isSubmitted) ...[
            SakuButton(
              key: const Key('incoming-accept'),
              label: _processing
                  ? 'Menyetujui Pesanan...'
                  : 'Terima & Sepakati Pesanan',
              onPressed: _processing ? null : () => _accept(currentOrder),
            ),
            SakuButton(
              key: const Key('incoming-reject'),
              label: 'Tolak Pesanan',
              variant: SakuButtonVariant.destructive,
              onPressed: _processing
                  ? null
                  : () => _reject(currentOrder, counterpartyShortName),
            ),
            const InfoBox(
              text: 'Jika menolak, pilih alasan agar komunikasi dengan klien tetap profesional.',
              tone: SakuTone.neutral,
              fontWeight: FontWeight.w500,
            ),
          ] else ...[
            InfoBox(
              text: isAccepted
                  ? (isPaid
                      ? 'Pembayaran pelanggan sudah lunas dan diamankan di Rekening Escrow! Tekan tombol di bawah untuk mulai mengerjakan pesanan.'
                      : 'Pesanan sudah Anda setujui. Menunggu pelanggan menyelesaikan pembayaran ke rekening escrow.')
                  : 'Status pesanan saat ini: ${currentOrder?.statusPesanan ?? statusKode}.',
              tone: (isAccepted && isPaid) ? SakuTone.success : SakuTone.escrow,
              fontWeight: FontWeight.w500,
            ),
            if (isAccepted && isPaid && currentOrder != null)
              SakuButton(
                key: const Key('provider-start-work'),
                label: _processing ? 'Memulai...' : 'Mulai Kerjakan Pesanan',
                onPressed: _processing ? null : () => _startWork(currentOrder),
              )
            else
              SakuButton(
                label: _processing ? 'Memuat...' : 'Segarkan Status Pesanan',
                onPressed: _processing ? null : () => _refreshOrder(currentOrder),
              ),
            if (canCancelPrePayment)
              SakuButton(
                label: 'Batalkan Pesanan',
                variant: SakuButtonVariant.destructive,
                onPressed:
                    _processing ? null : () => _cancelOrder(currentOrder),
              ),
          ],
        ] else ...[
          if (isAccepted && isPaid) ...[
            SakuButton(
              key: const Key('customer-track-paid-order'),
              label: 'Pantau Progres Pesanan',
              onPressed: () => Navigator.of(context).pushReplacementNamed(
                AppRoutes.tracking,
                arguments: currentOrder,
              ),
            ),
            const InfoBox(
              text: 'Pembayaran Anda sudah berhasil dan aman di Escrow. Menunggu penyedia jasa menekan Mulai Kerjakan.',
              tone: SakuTone.success,
              fontWeight: FontWeight.w500,
            ),
          ] else if (isAccepted) ...[
            SakuButton(
              key: const Key('customer-pay-escrow'),
              label: 'Lanjut Pembayaran Escrow',
              onPressed: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => EscrowPaymentPage(order: currentOrder),
                  ),
                );
              },
            ),
            const InfoBox(
              text: 'Penyedia jasa telah menyetujui pesanan Anda. Silakan amankan dana ke Rekening Bersama Escrow untuk memulai pengerjaan.',
              tone: SakuTone.escrow,
              fontWeight: FontWeight.w500,
            ),
          ] else ...[
            InfoBox(
              text: isSubmitted
                  ? 'Pesanan Anda sudah terkirim ke $counterpartyName. Menunggu penyedia jasa menyetujui pesanan sebelum pembayaran escrow dibuka.'
                  : 'Status pesanan saat ini: ${currentOrder?.statusPesanan ?? statusKode}.',
              tone: SakuTone.escrow,
              fontWeight: FontWeight.w500,
            ),
            if (currentOrder != null && currentOrder.orderId.isNotEmpty)
              SakuButton(
                key: const Key('order-open-chat'),
                label: 'Chat Penyedia ($counterpartyShortName)',
                onPressed: () => Navigator.of(context)
                    .pushNamed(AppRoutes.orderChat, arguments: currentOrder),
              ),
            SakuButton(
              key: const Key('customer-refresh-order'),
              label: _processing
                  ? 'Memeriksa Status...'
                  : 'Segarkan Status Pesanan',
              variant: SakuButtonVariant.outline,
              onPressed: _processing ? null : () => _refreshOrder(currentOrder),
            ),
          ],
          if (canCancelPrePayment)
            SakuButton(
              key: const Key('customer-cancel-order'),
              label: 'Batalkan Pesanan',
              variant: SakuButtonVariant.destructive,
              onPressed: _processing ? null : () => _cancelOrder(currentOrder),
            ),
        ],
      ],
    );
  }
}

class _RejectSheet extends StatefulWidget {
  const _RejectSheet({required this.clientName});

  final String clientName;

  @override
  State<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends State<_RejectSheet> {
  int _reason = 0;
  final _noteController = TextEditingController();

  static const _reasons = [
    'Jadwal pengerjaan saya saat ini sedang penuh',
    'Spesifikasi brief di luar keahlian/lingkup saya',
    'Tenggat waktu yang diminta terlalu singkat',
    'Alasan lainnya...',
  ];

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SakuSheetContent(
      title: 'Tolak Pesanan Ini?',
      message:
          'Beri tahu ${widget.clientName} alasan Anda tidak dapat menerima pesanan ini '
          'agar komunikasi tetap profesional:',
      body: [
        RadioOptions(
          options: _reasons,
          selected: _reason,
          onChanged: (i) => setState(() => _reason = i),
        ),
        SakuTextField(
          controller: _noteController,
          label: 'Catatan tambahan (opsional)',
          hint: 'Tuliskan pesan singkat untuk ${widget.clientName}...',
          minLines: 2,
          maxLines: 4,
        ),
      ],
      confirmLabel: 'Konfirmasi Tolak Pesanan',
      confirmVariant: SakuButtonVariant.destructive,
      cancelLabel: 'Kembali (Batal Menolak)',
      onConfirm: () {
        final selectedReason = _reasons[_reason];
        final extra = _noteController.text.trim();
        final fullReason = extra.isNotEmpty
            ? '$selectedReason ($extra)'
            : selectedReason;
        Navigator.of(context).pop(fullReason);
      },
    );
  }
}

class _CancelSheet extends StatefulWidget {
  const _CancelSheet();

  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends State<_CancelSheet> {
  int _reason = 0;
  final _noteController = TextEditingController();

  static const _reasons = [
    'Ingin mengubah spesifikasi atau jadwal pesanan',
    'Menemukan alternatif layanan lain',
    'Kebutuhan layanan dibatalkan',
    'Alasan lainnya...',
  ];

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SakuSheetContent(
      title: 'Batalkan Pesanan Ini?',
      message:
          'Karena pembayaran belum diverifikasi, pesanan dapat dibatalkan tanpa penalti. '
          'Pilih alasan pembatalan:',
      body: [
        RadioOptions(
          options: _reasons,
          selected: _reason,
          onChanged: (i) => setState(() => _reason = i),
        ),
        SakuTextField(
          controller: _noteController,
          label: 'Catatan tambahan (opsional)',
          hint: 'Tuliskan alasan singkat...',
          minLines: 2,
          maxLines: 4,
        ),
      ],
      confirmLabel: 'Konfirmasi Batalkan Pesanan',
      confirmVariant: SakuButtonVariant.destructive,
      cancelLabel: 'Kembali',
      onConfirm: () {
        final selectedReason = _reasons[_reason];
        final extra = _noteController.text.trim();
        final fullReason = extra.isNotEmpty
            ? '$selectedReason ($extra)'
            : selectedReason;
        Navigator.of(context).pop(fullReason);
      },
    );
  }
}