import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/demo/demo_data.dart';
import '../../../../core/di/app_dependencies.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/state/account_finance_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/public_profile_sheet.dart';
import '../../../../core/widgets/saku_buttons.dart';
import '../../../../core/widgets/saku_form.dart';
import '../../../../core/widgets/saku_sheets.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../../core/widgets/saku_transaction.dart';
import '../../../auth/data/auth_session.dart';
import '../../../discovery/domain/entities/service_listing.dart';
import '../../data/datasources/escrow_remote_data_source.dart';
import '../../data/models/escrow_order_model.dart';
import '../widgets/cancel_order_sheet.dart';
import 'order_create_page.dart';

/// Figma "13 · Diskusi brief" — chat dengan draf kesepakatan atau diskusi awal tersemat.
class OrderChatPage extends StatefulWidget {
  const OrderChatPage({super.key, this.order, this.listing});

  final EscrowOrderModel? order;
  final ServiceListing? listing;

  @override
  State<OrderChatPage> createState() => _OrderChatPageState();
}

class _OrderChatPageState extends State<OrderChatPage> {
  EscrowOrderModel? _overrideOrder;
  bool _submittingProposal = false;
  bool _acceptingOrder = false;
  bool _cancellingOrder = false;

  List<ChatMessage> _messages = const [];
  bool _loadingMessages = false;
  bool _sendingMessage = false;
  bool _initialized = false;
  Timer? _pollTimer;

  EscrowOrderModel? _resolveOrder(BuildContext context) {
    if (_overrideOrder != null) return _overrideOrder;
    if (widget.order != null) return widget.order;
    final args = ModalRoute.of(context)?.settings.arguments;
    return args is EscrowOrderModel ? args : null;
  }

  ServiceListing? _resolveListing(BuildContext context) {
    if (widget.listing != null) return widget.listing;
    final args = ModalRoute.of(context)?.settings.arguments;
    return args is ServiceListing ? args : null;
  }

  void _startPolling(String orderId) {
    if (orderId.isEmpty) return;
    _pollTimer?.cancel();
    var tick = 0;
    _pollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) {
        if (!mounted || !TickerMode.of(context)) return;
        tick++;
        _loadMessages(orderId, silent: true);
        if (tick % 2 == 0) {
          _refreshOrderDetail(orderId);
        }
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    final order = _resolveOrder(context);
    final listing = _resolveListing(context);
    if (order != null && order.orderId.isNotEmpty) {
      unawaited(
        AppScope.of(context)
            .escrowRepository
            .markOrderMessagesRead(order.orderId),
      );
      _refreshOrderDetail(order.orderId);
      _loadMessages(order.orderId);
      _startPolling(order.orderId);
    } else if (listing != null) {
      // Mode Pra-Order (klik "Chat Penyedia" sebelum ada pesanan resmi).
      _messages = const [];
    } else {
      final now = DateTime.now();
      _messages = [
        ChatMessage(
          text: 'Halo Mbak Salma, spanduk kateringnya ukuran 3×1 m ya. '
              'Foto ayam bakarnya sudah saya lampirkan.',
          time: formatTimeWib(now.subtract(const Duration(minutes: 8))),
        ),
        ChatMessage(
          text: 'Halo Pak Dimas! Siap, materi sudah saya terima. Saya kerjakan '
              'format CMYK siap cetak selesai dalam 3 hari dengan tarif Rp 50.000.',
          time: formatTimeWib(now.subtract(const Duration(minutes: 5))),
          mine: true,
        ),
        ChatMessage(
          text:
              'Baik Mbak, saya setuju. Saya langsung proses pembayarannya ya.',
          time: formatTimeWib(now.subtract(const Duration(minutes: 2))),
        ),
      ];
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  String? _resolveCurrentUserId(EscrowOrderModel? order) {
    final sessionId = AuthSession.instance.userId?.trim();
    if (sessionId != null && sessionId.isNotEmpty) return sessionId;

    if (order != null) {
      final opponentRole = (order.peranLawanTransaksi ?? '').toLowerCase();
      if (opponentRole.contains('penyedia') &&
          (order.pelangganId?.isNotEmpty ?? false)) {
        return order.pelangganId!.trim();
      }
      if (opponentRole.contains('pelanggan') &&
          (order.penyediaId?.isNotEmpty ?? false)) {
        return order.penyediaId!.trim();
      }
    }
    return null;
  }

  ChatMessage _mapJsonToChatMessage(
    Map<String, dynamic> json,
    String? currentUserId,
  ) {
    final senderId =
        (json['sender_id'] ?? json['pengirim_id'])?.toString().trim() ?? '';
    final rawTime = (json['dibuat_pada'] ?? json['created_at'])?.toString();
    final dt = rawTime != null ? DateTime.tryParse(rawTime)?.toLocal() : null;
    final timeStr =
        dt != null ? formatTimeWib(dt) : formatTimeWib(DateTime.now());

    return ChatMessage(
      text: (json['isi_pesan'] ?? json['pesan'])?.toString() ?? '',
      attachment: ChatAttachment.fromJson(json['lampiran']),
      time: timeStr,
      mine: currentUserId != null &&
          currentUserId.isNotEmpty &&
          senderId.toLowerCase() == currentUserId.toLowerCase(),
    );
  }

  bool _isProviderRole(EscrowOrderModel? order) {
    if (order == null) return false;
    return order.isCurrentUserProvider(_resolveCurrentUserId(order));
  }

  Future<void> _refreshOrderDetail(String orderId) async {
    try {
      final res =
          await AppScope.of(context).escrowRepository.fetchOrderDetail(orderId);
      if (!mounted || res.isFallback) return;
      setState(() => _overrideOrder = res.data);
    } catch (_) {}
  }

  Future<void> _acceptOrderFromChat(EscrowOrderModel currentOrder) async {
    if (_acceptingOrder || currentOrder.orderId.isEmpty) return;
    setState(() => _acceptingOrder = true);
    SakuMotion.tick();
    try {
      final res = await AppScope.of(context)
          .escrowRepository
          .acceptOrder(currentOrder.orderId);
      if (!mounted) return;
      setState(() => _overrideOrder = res.data);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Pesanan disetujui! Pelanggan kini dapat melakukan pembayaran.',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } on EscrowException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(e.message), backgroundColor: Colors.red.shade700),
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
      if (mounted) setState(() => _acceptingOrder = false);
    }
  }

  Future<void> _loadMessages(String orderId, {bool silent = false}) async {
    if (!silent && mounted) setState(() => _loadingMessages = true);
    try {
      final repo = AppScope.of(context).escrowRepository;
      final res = await repo.fetchOrderMessages(orderId);
      if (!mounted) return;
      final myId = _resolveCurrentUserId(_resolveOrder(context));

      setState(() {
        _messages =
            res.data.map((e) => _mapJsonToChatMessage(e, myId)).toList();
      });
      if (res.data.isNotEmpty) {
        unawaited(repo.markOrderMessagesRead(orderId));
      }
    } catch (_) {
      // Abaikan error saat background polling
    } finally {
      if (!silent && mounted) setState(() => _loadingMessages = false);
    }
  }

  /// Pilih foto (galeri/kamera) atau dokumen, lalu kirim sebagai lampiran.
  Future<bool> _attach(EscrowOrderModel? currentOrder, String caption) async {
    if (_sendingMessage) return false;
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showSakuSheet<String>(
      context,
      // Material transparan: efek ketuk ListTile tampil di dalam sheet.
      builder: (ctx) => Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (final (key, icon, label) in const [
              ('gallery', Icons.photo_library_outlined, 'Foto dari Galeri'),
              ('camera', Icons.photo_camera_outlined, 'Ambil Foto'),
              (
                'file',
                Icons.description_outlined,
                'Dokumen (PDF, Word, Excel, dll.)'
              ),
            ])
              ListTile(
                key: Key('attach-$key'),
                leading: Icon(icon, color: AppColors.primary),
                title: Text(label),
                onTap: () => Navigator.of(ctx).pop(key),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return false;

    ChatAttachment? attachment;
    try {
      if (choice == 'file') {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ChatAttachment.documentExtensions,
        );
        if (file == null) return false;
        final mime = ChatAttachment.mimeFor(file.name);
        if (mime == null) {
          messenger.showSnackBar(const SnackBar(
            content: Text('Jenis file ini belum didukung.'),
          ));
          return false;
        }
        final size = await file.length() ?? 0;
        if (size > ChatAttachment.maxBytes) {
          messenger.showSnackBar(const SnackBar(
            content: Text('File terlalu besar. Maksimal 1,4 MB.'),
          ));
          return false;
        }
        attachment = ChatAttachment.fromBytes(
          name: file.name,
          mime: mime,
          bytes: await file.readAsBytes(),
        );
      } else {
        final photo = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1280,
          maxHeight: 1280,
          imageQuality: 75,
        );
        if (photo == null) return false;
        final bytes = await photo.readAsBytes();
        if (bytes.length > ChatAttachment.maxBytes) {
          messenger.showSnackBar(const SnackBar(
            content: Text('Foto terlalu besar. Maksimal 1,4 MB.'),
          ));
          return false;
        }
        final mime = ChatAttachment.mimeFor(photo.name) ?? 'image/jpeg';
        attachment = ChatAttachment.fromBytes(
            name: photo.name, mime: mime, bytes: bytes);
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
        content: Text('File tidak bisa dibuka. Izinkan akses lalu coba lagi.'),
      ));
      return false;
    }
    if (!mounted) return false;
    // Teks yang sedang diketik ikut terkirim sebagai keterangan.
    return _handleSendMessage(
      caption,
      currentOrder,
      attachment: attachment,
    );
  }

  Future<bool> _handleSendMessage(
    String text,
    EscrowOrderModel? currentOrder, {
    ChatAttachment? attachment,
  }) async {
    final activeListing = _resolveListing(context);
    if (currentOrder == null &&
        (activeListing == null || AppConfig.useMockData || activeListing.id.isEmpty)) {
      final now = DateTime.now();
      setState(() {
        _messages = [
          ..._messages,
          ChatMessage(
            text: text,
            time: formatTimeWib(now),
            mine: true,
            attachment: attachment,
          ),
        ];
      });
      return true;
    }

    setState(() => _sendingMessage = true);
    try {
      final repo = AppScope.of(context).escrowRepository;
      var targetOrder = currentOrder;
      if (targetOrder == null && activeListing != null) {
        final createdRes = await repo.createOrder(
          listingId: activeListing.id,
          deskripsiKebutuhan: 'Diskusi layanan: ${activeListing.title}',
          hargaDisepakati: activeListing.price?.round() ?? 50000,
          durasiHari: activeListing.deliveryDays ?? 3,
          catatanKlien: 'Memulai diskusi melalui Chat Penyedia.',
          isInquiry: true,
        );
        if (!mounted) return false;
        if (createdRes.isFallback) {
          final now = DateTime.now();
          setState(() {
            _messages = [
              ..._messages,
              ChatMessage(
                text: text,
                time: formatTimeWib(now),
                mine: true,
                attachment: attachment,
              ),
            ];
          });
          return true;
        }
        targetOrder = createdRes.data;
        setState(() => _overrideOrder = targetOrder);
        _startPolling(targetOrder.orderId);
      }

      if (targetOrder == null || targetOrder.orderId.isEmpty) {
        return false;
      }

      final res = await repo.sendOrderMessage(
        orderId: targetOrder.orderId,
        isiPesan: text,
        lampiran: attachment?.toJson(),
      );
      if (!mounted) return false;
      // Server lama mengabaikan lampiran (lihat
      // docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md): beri tahu pengguna.
      if (attachment != null && res.data['lampiran'] == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
            'Kirim lampiran belum didukung server. Pesan teks tetap terkirim.',
          ),
        ));
      }
      final myId = _resolveCurrentUserId(targetOrder);
      setState(() {
        _messages = [..._messages, _mapJsonToChatMessage(res.data, myId)];
      });
      return true;
    } on EscrowException catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          // Server lama menolak pesan tanpa teks (lampiran saja) dengan 422.
          content: Text(attachment != null && e.code == 'VALIDATION_ERROR'
              ? 'Kirim lampiran belum didukung server.'
              : e.message),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return false;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Gagal mengirim pesan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return false;
    } finally {
      if (mounted) setState(() => _sendingMessage = false);
    }
  }

  /// POST /api/v1/orders/:id/proposals (Negosiasi scope, harga, atau tenggat)
  Future<void> _openProposalSheet(EscrowOrderModel currentOrder) async {
    if (_submittingProposal) return;

    final draft = await showSakuSheet<_ProposalDraft>(
      context,
      builder: (_) => _ProposalSheet(order: currentOrder),
    );

    if (draft == null || !mounted) return;

    if (currentOrder.orderId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Mode demo: Proposal negosiasi diperbarui secara lokal.'),
        ),
      );
      return;
    }

    setState(() => _submittingProposal = true);
    final repo = AppScope.of(context).escrowRepository;

    try {
      final result = await repo.submitProposal(
        orderId: currentOrder.orderId,
        deskripsiRuangLingkup: draft.scope,
        hargaTawaran: draft.price,
        tenggatUsulan: DateTime.now().toUtc().add(Duration(days: draft.days)),
      );

      if (!mounted) return;
      setState(() => _overrideOrder = result.data);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Proposal perubahan kesepakatan berhasil dikirim! Menunggu persetujuan penyedia.',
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
            friendlyErrorMessage(e, fallback: 'Gagal mengirim proposal.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _submittingProposal = false);
    }
  }

  Future<void> _proceedToPayment(EscrowOrderModel? currentOrder) async {
    SakuMotion.tick();

    // Cek sinkronisasi status terbaru dari backend jika memiliki orderId asli
    if (currentOrder != null && currentOrder.orderId.isNotEmpty) {
      final repo = AppScope.of(context).escrowRepository;
      final latestRes = await repo.fetchOrderDetail(currentOrder.orderId);
      final latestOrder = latestRes.isFallback ? currentOrder : latestRes.data;

      if (!mounted) return;

      // Sesuai kontrak API v1.3: Pembayaran hanya bisa dilakukan jika status = accepted & belum lunas
      if (!latestRes.isFallback &&
          (latestOrder.paymentStatusKode?.toLowerCase() == 'success' ||
              latestOrder.bolehLanjutInProgress)) {
        setState(() => _overrideOrder = latestOrder);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Pembayaran untuk pesanan ini sudah lunas dan dana aman di Escrow.',
            ),
            backgroundColor: Colors.green.shade700,
          ),
        );
        return;
      }

      if (!latestRes.isFallback && latestOrder.statusKode != 'accepted') {
        setState(() => _overrideOrder = latestOrder);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pesanan berstatus "${latestOrder.statusPesanan}". '
              'Penyedia jasa harus menyetujui kesepakatan terlebih dahulu sebelum pembayaran.',
            ),
            backgroundColor: Colors.orange.shade800,
          ),
        );
        return;
      }

      await Navigator.of(context).pushNamed(
        AppRoutes.payment,
        arguments: latestOrder,
      );
      if (mounted) {
        await _refreshOrderDetail(currentOrder.orderId);
      }
      return;
    }

    await Navigator.of(context).pushNamed(
      AppRoutes.payment,
      arguments: currentOrder,
    );
  }

  Future<void> _submitInquiryOrder(
    EscrowOrderModel? currentOrder,
    ServiceListing? activeListing,
  ) async {
    if (_submittingProposal) return;
    if (activeListing != null) {
      await Navigator.of(context).pushNamed(
        AppRoutes.orderService,
        arguments: OrderCreateArgs(
          listing: activeListing,
          existingOrder: currentOrder,
        ),
      );
      if (mounted && currentOrder != null && currentOrder.orderId.isNotEmpty) {
        await _refreshOrderDetail(currentOrder.orderId);
      }
      return;
    }

    if (currentOrder == null || currentOrder.orderId.isEmpty) return;

    final draft = await showSakuSheet<_ProposalDraft>(
      context,
      builder: (_) => _ProposalSheet(
        order: currentOrder,
        title: 'Ajukan Pesanan Resmi',
        message: 'Lengkapi deskripsi kebutuhan, harga, dan tenggat waktu:',
        confirmLabel: 'Ajukan Pesanan',
      ),
    );
    if (draft == null || !mounted) return;

    setState(() => _submittingProposal = true);
    final repo = AppScope.of(context).escrowRepository;
    try {
      final res = await repo.submitInquiryOrder(
        orderId: currentOrder.orderId,
        deskripsiKebutuhan: draft.scope,
        hargaDisepakati: draft.price,
        durasiHari: draft.days,
      );
      if (!mounted) return;
      setState(() => _overrideOrder = res.data);
      unawaited(AccountFinanceStore.instance.refreshLive(escrowRepository: repo));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Pesanan resmi berhasil diajukan! Menunggu konfirmasi penyedia jasa.',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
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
            friendlyErrorMessage(e, fallback: 'Gagal mengajukan pesanan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _submittingProposal = false);
    }
  }

  Future<void> _cancelOrder(EscrowOrderModel currentOrder) async {
    if (_cancellingOrder || currentOrder.orderId.isEmpty) return;
    final reasonText = await showCancelOrderSheet(context);
    if (reasonText == null || !mounted) return;

    setState(() => _cancellingOrder = true);
    final repo = AppScope.of(context).escrowRepository;
    try {
      await repo.cancelOrder(currentOrder.orderId, alasan: reasonText);
      if (!mounted) return;
      await _refreshOrderDetail(currentOrder.orderId);
      unawaited(AccountFinanceStore.instance.refreshLive(escrowRepository: repo));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pesanan berhasil dibatalkan.'),
          backgroundColor: Colors.green.shade700,
        ),
      );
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
            friendlyErrorMessage(e, fallback: 'Gagal membatalkan pesanan.'),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _cancellingOrder = false);
    }
  }

  Widget _buildAgreementActions(
    EscrowOrderModel? currentOrder,
    ServiceListing? activeListing,
  ) {
    final isInquiryMode = currentOrder?.isInquiry == true ||
        (currentOrder == null && activeListing != null);

    if (isInquiryMode) {
      final isProvider = _isProviderRole(currentOrder);
      if (isProvider) {
        return const InfoBox(
          text:
              'Calon pelanggan sedang berdiskusi & belum mengajukan pesanan resmi.',
          tone: SakuTone.neutral,
          fontWeight: FontWeight.w500,
        );
      }
      return SakuButton(
        key: const Key('chat-submit-inquiry'),
        label: _submittingProposal ? 'Mengajukan Pesanan...' : 'Ajukan Pesanan',
        onPressed: _submittingProposal
            ? null
            : () => _submitInquiryOrder(currentOrder, activeListing),
      );
    }

    if (currentOrder == null || currentOrder.orderId.isEmpty) {
      return SakuButton(
        key: const Key('chat-agree'),
        label: 'Setujui & Lanjut ke Pembayaran',
        onPressed: () => _proceedToPayment(currentOrder),
      );
    }

    final isProvider = _isProviderRole(currentOrder);
    final status = currentOrder.statusKode.toLowerCase();

    if (status == 'requested' ||
        status == 'submitted' ||
        status == 'diajukan' ||
        status == 'negotiating') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (isProvider)
            SakuButton(
              key: const Key('chat-provider-accept'),
              label: _acceptingOrder
                  ? 'Menyetujui Pesanan...'
                  : 'Terima & Sepakati Pesanan',
              onPressed: _acceptingOrder
                  ? null
                  : () => _acceptOrderFromChat(currentOrder),
            )
          else
            const InfoBox(
              text:
                  'Menunggu penyedia jasa menyetujui pesanan sebelum Anda bisa membayar.',
              tone: SakuTone.neutral,
              fontWeight: FontWeight.w500,
            ),
          OutlinedButton(
            onPressed: _submittingProposal
                ? null
                : () => _openProposalSheet(currentOrder),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(40),
            ),
            child: Text(
              _submittingProposal
                  ? 'Mengirim Proposal...'
                  : 'Ajukan Penyesuaian Harga / Tenggat',
            ),
          ),
          if (!isProvider)
            TextButton(
              key: const Key('chat-cancel-unpaid'),
              onPressed:
                  _cancellingOrder ? null : () => _cancelOrder(currentOrder),
              style: TextButton.styleFrom(
                foregroundColor: Colors.red.shade700,
              ),
              child: Text(
                _cancellingOrder ? 'Membatalkan...' : 'Batalkan Pesanan',
              ),
            ),
        ],
      );
    }

    if (status == 'accepted' || status == 'disepakati') {
      final isPaid = currentOrder.bolehLanjutInProgress ||
          currentOrder.paymentStatusKode?.toLowerCase() == 'success';
      if (isPaid) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            InfoBox(
              key: const Key('chat-payment-paid-banner'),
              text: isProvider
                  ? '✓ Pelanggan sudah membayar (${formatRupiah(currentOrder.harga)}). Dana aman di Escrow dan siap Anda kerjakan.'
                  : '✓ Pembayaran lunas (${formatRupiah(currentOrder.harga)}). Dana aman di Escrow, menunggu penyedia memulai pengerjaan.',
              tone: SakuTone.success,
              fontWeight: FontWeight.w600,
            ),
            SakuButton(
              key: const Key('chat-track-paid'),
              label: isProvider
                  ? 'Mulai Kerjakan & Pantau Pesanan'
                  : 'Pantau Status Pesanan',
              onPressed: () async {
                await Navigator.of(context).pushNamed(
                  AppRoutes.tracking,
                  arguments: currentOrder,
                );
                if (mounted) await _refreshOrderDetail(currentOrder.orderId);
              },
            ),
          ],
        );
      }

      final countdownText = formatPaymentCountdown(
        currentOrder.detikSisaBayar,
        currentOrder.batasPembayaran,
      );
      final expired = currentOrder.isPaymentExpired;

      if (isProvider) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            InfoBox(
              text: expired
                  ? 'Batas waktu pembayaran 24 jam telah habis.'
                  : 'Pesanan disepakati! Menunggu pembayaran pelanggan ($countdownText · otomatis batal bila lewat 24 jam).',
              tone: expired ? SakuTone.warning : SakuTone.escrow,
              fontWeight: FontWeight.w500,
            ),
            if (expired)
              SakuButton(
                key: const Key('chat-cancel-unpaid'),
                label: _cancellingOrder
                    ? 'Membatalkan...'
                    : 'Batalkan (Lewat Batas 24 Jam)',
                variant: SakuButtonVariant.destructive,
                onPressed:
                    _cancellingOrder ? null : () => _cancelOrder(currentOrder),
              ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          InfoBox(
            key: const Key('chat-payment-deadline-banner'),
            text: expired
                ? 'Batas waktu pembayaran 24 jam telah berakhir.'
                : 'Sisa waktu pembayaran: $countdownText (otomatis batal jika melewati 24 jam).',
            tone: expired ? SakuTone.warning : SakuTone.escrow,
            fontWeight: FontWeight.w500,
          ),
          SakuButton(
            key: const Key('chat-agree'),
            label: expired ? 'Batas Waktu Pembayaran Habis' : 'Bayar Sekarang',
            onPressed: expired ? null : () => _proceedToPayment(currentOrder),
          ),
          OutlinedButton(
            key: const Key('chat-cancel-unpaid'),
            onPressed:
                _cancellingOrder ? null : () => _cancelOrder(currentOrder),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade700,
              side: BorderSide(color: Colors.red.shade300),
              minimumSize: const Size.fromHeight(40),
            ),
            child: Text(
              _cancellingOrder ? 'Membatalkan...' : 'Batalkan Pesanan',
            ),
          ),
        ],
      );
    }

    if (status == 'completed' || status == 'selesai') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const InfoBox(
            text:
                'Pesanan telah selesai & dana simulasi telah diteruskan ke penyedia jasa.',
            tone: SakuTone.success,
            fontWeight: FontWeight.w500,
          ),
          SakuButton(
            label: isProvider ? 'Lihat Ringkasan Pesanan' : 'Lihat Ringkasan & Ulasan',
            onPressed: () async {
              await Navigator.of(context).pushNamed(
                AppRoutes.orderDone,
                arguments: currentOrder,
              );
              if (mounted) await _refreshOrderDetail(currentOrder.orderId);
            },
          ),
        ],
      );
    }

    if (status == 'rejected' ||
        status == 'cancelled' ||
        status == 'dibatalkan' ||
        status == 'ditolak') {
      return InfoBox(
        text: 'Pesanan berstatus "${currentOrder.statusPesanan}".',
        tone: SakuTone.danger,
        fontWeight: FontWeight.w500,
      );
    }

    final targetRoute = isProvider
        ? AppRoutes.workroom
        : (status == 'awaiting_review'
            ? AppRoutes.reviewWork
            : AppRoutes.tracking);
    final label = isProvider
        ? 'Buka Ruang Kerja Penyedia'
        : (status == 'awaiting_review'
            ? 'Periksa Hasil Pekerjaan'
            : 'Pantau Progres Pesanan');

    return SakuButton(
      label: label,
      onPressed: () async {
        await Navigator.of(context).pushNamed(targetRoute, arguments: currentOrder);
        if (mounted) await _refreshOrderDetail(currentOrder.orderId);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const demo = DemoData.order;
    final currentOrder = _resolveOrder(context);
    final activeListing = _resolveListing(context);
    final isInquiryMode = currentOrder?.isInquiry == true ||
        (currentOrder == null && activeListing != null);

    final providerName = currentOrder?.opponentDisplayName(
          _resolveCurrentUserId(currentOrder),
          activeListing?.providerName ?? demo.provider,
        ) ??
        activeListing?.providerName ??
        demo.provider;
    final orderCode = currentOrder != null && currentOrder.orderId.isNotEmpty
        ? currentOrder.kodePesanan
        : (activeListing != null ? 'Diskusi Awal' : '#SK-2026-091');
    final serviceTitle = currentOrder?.judulLayanan ??
        activeListing?.title ??
        'Spanduk 3×1 m';
    final amount = currentOrder?.harga ??
        activeListing?.price?.round() ??
        demo.amount;
    final deadlineDays = currentOrder?.detikTersisa != null
        ? (((currentOrder!.detikTersisa! - 1800).clamp(0, 31536000)) / 86400)
            .ceil()
            .clamp(1, 365)
        : (activeListing?.deliveryDays ?? demo.deadlineDays);

    final isProvider = _isProviderRole(currentOrder);
    final partnerId = currentOrder == null
        ? (activeListing?.providerId ?? '')
        : (isProvider
            ? (currentOrder.pelangganId ?? '')
            : (currentOrder.penyediaId ?? ''));

    final templates = isProvider
        ? [
            'Halo Kak, brief pesanan $orderCode sudah saya terima dan siap dikerjakan.',
            'Estimasi pengerjaan $deadlineDays hari. Apakah ada referensi tambahan?',
            'Draf pratinjau sedang saya siapkan, akan segera saya kirimkan tautannya.',
            'Hasil kerja sudah selesai dikirim lewat tombol Kirim Hasil Karya.',
          ]
        : [
            'Halo Kak, ini detail tambahan & referensi untuk pesanan $orderCode.',
            'Apakah estimasi selesai tetap $deadlineDays hari?',
            'Mohon kabari jika sudah ada pratinjau awal ya.',
            'Link referensi aset: https://drive.google.com/',
          ];

    return PinnedChatScaffold(
      loading: _loadingMessages,
      sending: _sendingMessage,
      messages: _messages,
      quickTemplates: templates,
      emptyNotice: (isInquiryMode ||
              (currentOrder != null && currentOrder.orderId.isNotEmpty))
          ? (isInquiryMode
              ? 'Belum ada pesan. Tanyakan detail layanan atau ajukan pesanan bila siap.'
              : 'Belum ada pesan. Mulai diskusi brief, detail pekerjaan, atau tenggat di bawah.')
          : null,
      onSendMessage: (text) => _handleSendMessage(text, currentOrder),
      onAttach: (text) => _attach(currentOrder, text),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: PageHeader(
                  providerName,
                  subtitle: '$orderCode · Diskusi Pesanan',
                ),
              ),
              if (partnerId.isNotEmpty)
                TextButton.icon(
                  onPressed: () => showPublicProfileSheet(
                    context,
                    userId: partnerId,
                    fallbackName: providerName,
                  ),
                  icon: const Icon(Icons.person_outline_rounded, size: 16),
                  label: const Text('Lihat Profil'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryPressed,
                    backgroundColor: AppColors.primarySurface,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          // Hanya tampil bila server mengirim data aktivitas lawan (≤ 2 menit).
          if (currentOrder?.isLawanOnline() ?? false)
            const Text(
              'Online',
              key: Key('chat-online'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
        ],
      ),
      agreementCard: InfoBox(
        tone: isInquiryMode ? SakuTone.neutral : SakuTone.escrow,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isInquiryMode ? 'DISKUSI LAYANAN' : 'DRAFT KESEPAKATAN',
                  style: TextStyle(
                    fontSize: 10,
                    height: 14 / 10,
                    fontWeight: FontWeight.w700,
                    color: isInquiryMode
                        ? AppColors.textSecondary
                        : AppColors.escrowText,
                  ),
                ),
                if (isInquiryMode)
                  const Text(
                    'BELUM DIAJUKAN',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  )
                else if (currentOrder != null)
                  Text(
                    currentOrder.statusPesanan.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
              ],
            ),
            Text(
              isInquiryMode
                  ? '$serviceTitle · Estimasi: ${formatRupiah(amount)}\n'
                      'Belum ada pengajuan pesanan resmi.'
                  : '$serviceTitle · Harga: ${formatRupiah(amount)}\n'
                      'Tenggat: $deadlineDays Hari',
              style: const TextStyle(
                fontSize: 13,
                height: 18 / 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            _buildAgreementActions(currentOrder, activeListing),
          ],
        ),
      ),
    );
  }
}

class _ProposalDraft {
  const _ProposalDraft({
    required this.scope,
    required this.price,
    required this.days,
  });

  final String scope;
  final int price;
  final int days;
}

class _ProposalSheet extends StatefulWidget {
  const _ProposalSheet({
    required this.order,
    this.title = 'Ajukan Penyesuaian Kesepakatan',
    this.message = 'Usulkan perubahan ruang lingkup, harga tawaran, atau tenggat waktu:',
    this.confirmLabel = 'Kirim Proposal',
  });

  final EscrowOrderModel order;
  final String title;
  final String message;
  final String confirmLabel;

  @override
  State<_ProposalSheet> createState() => _ProposalSheetState();
}

class _ProposalSheetState extends State<_ProposalSheet> {
  late final TextEditingController _scopeCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _daysCtrl;

  @override
  void initState() {
    super.initState();
    _scopeCtrl = TextEditingController(
      text: widget.order.deskripsiBrief ?? widget.order.judulLayanan,
    );
    _priceCtrl = TextEditingController(text: widget.order.harga.toString());
    final initialDays = widget.order.detikTersisa != null
        ? (((widget.order.detikTersisa! - 1800).clamp(0, 31536000)) / 86400)
            .ceil()
            .clamp(1, 365)
        : 3;
    _daysCtrl = TextEditingController(text: initialDays.toString());
  }

  @override
  void dispose() {
    _scopeCtrl.dispose();
    _priceCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SakuSheetContent(
      title: widget.title,
      message: widget.message,
      body: [
        SakuTextField(
          controller: _scopeCtrl,
          label: 'Deskripsi Ruang Lingkup (Min. 10 Karakter)',
          minLines: 2,
          maxLines: 4,
        ),
        SakuTextField(
          controller: _priceCtrl,
          label: 'Harga Tawaran (Rp)',
          keyboardType: TextInputType.number,
        ),
        SakuTextField(
          controller: _daysCtrl,
          label: 'Usulan Tenggat (Hari)',
          keyboardType: TextInputType.number,
        ),
      ],
      confirmLabel: widget.confirmLabel,
      cancelLabel: 'Batal',
      onConfirm: () {
        final scope = _scopeCtrl.text.trim();
        final price =
            int.tryParse(_priceCtrl.text.trim()) ?? widget.order.harga;
        final days = int.tryParse(_daysCtrl.text.trim()) ?? 3;
        Navigator.of(context).pop(
          _ProposalDraft(
            scope: scope.length >= 10 ? scope : '$scope (Penyesuaian brief)',
            price: price > 0 ? price : widget.order.harga,
            days: days > 0 ? days : 1,
          ),
        );
      },
    );
  }
}
