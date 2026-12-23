import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../features/auth/data/auth_session.dart';
import '../../features/escrow/data/models/escrow_order_model.dart';
import '../../features/escrow/data/models/escrow_payment_model.dart';
import '../../features/escrow/domain/repositories/escrow_repository.dart';
import '../config/app_config.dart';
import '../demo/demo_data.dart';
import '../utils/formatters.dart';

/// Catatan mutasi dompet simulasi (disusun dari transaksi real & penarikan
/// simulasi di sesi aktif, atau data contoh saat `AppConfig.useMockData`).
class WalletMutation {
  const WalletMutation({
    required this.title,
    required this.amountLabel,
    required this.note,
    this.incoming = false,
  });

  final String title;
  final String amountLabel;
  final String note;
  final bool incoming;
}

/// Sumber kebenaran tunggal untuk saldo, dana ditahan escrow, jumlah transaksi
/// aktif, jumlah layanan aktif, dan riwayat mutasi di Beranda, Dompet,
/// Aktivitas, dan Profil agar selalu sinkron dan dimulai dari Rp 0 untuk akun baru.
class AccountFinanceStore extends ChangeNotifier {
  AccountFinanceStore._({bool? useMockOverride})
      : _useMockOverride = useMockOverride;

  static final AccountFinanceStore instance = AccountFinanceStore._();

  @visibleForTesting
  factory AccountFinanceStore.forTest({bool useMock = false}) =>
      AccountFinanceStore._(useMockOverride: useMock);

  final bool? _useMockOverride;

  String? _activeUserId;
  int _earnedBalance = 0;
  int _withdrawnTotal = 0;
  int _escrowHeld = 0;
  int _activeOrderCount = 0;
  int _myServiceCount = 0;
  bool _syncedOnce = false;
  bool _refreshing = false;

  final List<WalletMutation> _withdrawals = [];
  List<WalletMutation> _orderMutations = const [];
  int? _serverWalletBalance;
  List<WalletMutation>? _serverMutations;

  bool get _useMock => _useMockOverride ?? AppConfig.useMockData;

  /// Saldo dompet SakuSkill yang siap dipakai transaksi/ditarik.
  /// - Mode mock awal: Rp 250.000
  /// - Mode live setelah sinkronisasi: `saldo_dompet` dari PostgreSQL (saldo awal Rp 100.000/akun)
  /// - Mode `forTest(useMock: false)` sebelum sync: Rp 0
  int get availableBalance {
    if (_useMock && !_syncedOnce) {
      final net = 250000 - _withdrawnTotal;
      return net > 0 ? net : 0;
    }
    if (_serverWalletBalance != null) {
      return _serverWalletBalance! > 0 ? _serverWalletBalance! : 0;
    }
    final net = _earnedBalance - _withdrawnTotal;
    return net > 0 ? net : 0;
  }

  /// Dana yang sedang ditahan sementara pada transaksi escrow aktif.
  int get escrowHeld =>
      (_useMock && !_syncedOnce) ? DemoData.escrowHeld.toInt() : _escrowHeld;

  int get activeOrderCount =>
      (_useMock && !_syncedOnce) ? 1 : _activeOrderCount;

  int get myServiceCount =>
      (_useMock && !_syncedOnce) ? DemoData.myServices.length : _myServiceCount;

  bool get isRefreshing => _refreshing;

  List<WalletMutation> get mutations {
    if (_useMock && !_syncedOnce) {
      return List.unmodifiable([
        ..._withdrawals,
        const WalletMutation(
          title: 'Dana Masuk',
          amountLabel: '+Rp 50.000',
          note: 'Spanduk Berkah Cibiru · Hari ini',
          incoming: true,
        ),
        const WalletMutation(
          title: 'Penarikan Dana',
          amountLabel: '-Rp 100.000',
          note: 'Transfer Rekening Mandiri · 8 Nov 2026',
        ),
      ]);
    }
    if (_serverMutations != null && _serverMutations!.isNotEmpty) {
      return List.unmodifiable(_serverMutations!);
    }
    return List.unmodifiable([..._withdrawals, ..._orderMutations]);
  }

  /// Memperbarui ringkasan keuangan dari order penyedia & pelanggan yang real.
  void syncFromOrders({
    required List<EscrowOrderModel> providerOrders,
    required List<EscrowOrderModel> customerOrders,
    String? userId,
  }) {
    if (userId != null && userId.isNotEmpty && userId != _activeUserId) {
      _activeUserId = userId;
      _withdrawnTotal = 0;
      _withdrawals.clear();
      _serverWalletBalance = null;
      _serverMutations = null;
    }

    _syncedOnce = true;

    _earnedBalance = providerOrders
        .where((o) => o.statusKode.toLowerCase() == 'completed')
        .fold<int>(0, (sum, o) => sum + o.harga);

    const terminalStatuses = {'completed', 'rejected', 'cancelled'};
    final seenOrderIds = <String>{};
    final combined = <EscrowOrderModel>[];
    for (final order in [...providerOrders, ...customerOrders]) {
      if (order.orderId.isEmpty || seenOrderIds.add(order.orderId)) {
        combined.add(order);
      }
    }

    final activeOrders = combined
        .where((o) => !terminalStatuses.contains(o.statusKode.toLowerCase()))
        .toList(growable: false);

    _activeOrderCount = activeOrders.length;
    _escrowHeld = activeOrders
        .where((o) => o.bolehLanjutInProgress)
        .fold<int>(0, (sum, o) => sum + o.harga);

    final mutations = <WalletMutation>[];
    for (final o in providerOrders) {
      if (o.statusKode.toLowerCase() == 'completed') {
        mutations.add(
          WalletMutation(
            title: 'Dana Diteruskan ke Penyedia',
            amountLabel: '+${formatRupiah(o.harga)}',
            note: '${o.judulLayanan} · ${o.kodePesanan}',
            incoming: true,
          ),
        );
      }
    }
    for (final o in customerOrders) {
      if (o.bolehLanjutInProgress ||
          o.statusKode.toLowerCase() == 'completed') {
        mutations.add(
          WalletMutation(
            title: 'Pembayaran Pesanan (Simulasi)',
            amountLabel: '-${formatRupiah(o.harga)}',
            note: '${o.judulLayanan} · ${o.kodePesanan}',
          ),
        );
      }
    }
    _orderMutations = mutations;
    notifyListeners();
  }

  void setMyServiceCount(int count) {
    final normalized = count < 0 ? 0 : count;
    if (_myServiceCount == normalized && _syncedOnce) return;
    _myServiceCount = normalized;
    _syncedOnce = true;
    notifyListeners();
  }

  /// Menyegarkan saldo, escrow, dan jumlah layanan aktif langsung dari backend.
  Future<void> refreshLive({
    required EscrowRepository escrowRepository,
    http.Client? client,
  }) async {
    if (_useMock || _refreshing) return;
    final token = AuthSession.instance.accessToken;
    final uid = AuthSession.instance.userId;
    if (token == null || token.isEmpty) return;

    _refreshing = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        escrowRepository.fetchMyOrders(peran: ''),
        _fetchMyListingsCount(token, client: client),
        escrowRepository.fetchWalletSummary(),
        _syncUserProfile(token, client: client),
      ]);

      final allRes = results[0] as EscrowActionResult<List<EscrowOrderModel>>;
      final serviceCount = results[1] as int?;
      final walletRes = results[2] as EscrowActionResult<WalletSummaryModel>;

      if (serviceCount != null) {
        _myServiceCount = serviceCount;
      }

      if (!allRes.isFallback) {
        final normUid = (uid ?? '').trim().toLowerCase();
        final custOrders = allRes.data
            .where((o) => (o.pelangganId ?? '').trim().toLowerCase() == normUid)
            .toList(growable: false);
        final provOrders = allRes.data
            .where((o) => (o.penyediaId ?? '').trim().toLowerCase() == normUid)
            .toList(growable: false);
        syncFromOrders(
          providerOrders: provOrders,
          customerOrders: custOrders,
          userId: uid,
        );
      }

      if (!walletRes.isFallback) {
        _serverWalletBalance = walletRes.data.saldoDompet;
        _serverMutations = walletRes.data.mutations
            .map(
              (m) => WalletMutation(
                title: m.judul,
                amountLabel:
                    '${m.isCredit ? '+' : '-'}${formatRupiah(m.nominal.abs())}',
                note: m.catatan.isNotEmpty ? m.catatan : m.referensi,
                incoming: m.isCredit,
              ),
            )
            .toList(growable: false);
      }
    } catch (_) {
      // Pertahankan state terakhir jika jaringan gagal
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  /// Memperbarui saldo dompet secara langsung dari respons transaksi backend.
  void applyWalletBalance(int? saldo) {
    if (saldo == null || _useMock) return;
    _serverWalletBalance = saldo;
    _syncedOnce = true;
    notifyListeners();
  }

  /// Penarikan saldo terhubung backend PostgreSQL (fallback ke mock saat offline).
  Future<String?> withdrawLive({
    required EscrowRepository escrowRepository,
    required int amount,
    required String methodLabel,
    required String destinationAccount,
  }) async {
    if (_useMock) {
      return simulateWithdraw(
        amount: amount,
        methodLabel: methodLabel,
        destinationAccount: destinationAccount,
      );
    }

    final trimmedDest = destinationAccount.trim();
    if (trimmedDest.length < 4) {
      return 'Masukkan nomor rekening / e-wallet minimal 4 digit.';
    }
    if (amount < 1000) {
      return 'Minimal penarikan saldo adalah Rp 1.000.';
    }
    if (amount > availableBalance) {
      return 'Saldo tidak mencukupi (tersedia ${formatRupiah(availableBalance)}).';
    }

    try {
      final res = await escrowRepository.withdrawWallet(
        nominal: amount,
        methodLabel: methodLabel,
        destinationAccount: trimmedDest,
      );
      if (res.isFallback) {
        return 'Gagal terhubung ke server untuk memproses penarikan.';
      }
      _serverWalletBalance = res.data;
      notifyListeners();
      await refreshLive(escrowRepository: escrowRepository);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('EscrowException: ', '');
    }
  }

  Future<int?> _fetchMyListingsCount(String token, {http.Client? client}) async {
    try {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/listings/me');
      final headers = {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };
      final res = await (client != null ? client.get(uri, headers: headers) : http.get(uri, headers: headers))
          .timeout(AppConfig.networkTimeout);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = decoded['data'] as List<dynamic>? ?? const [];
        return list.length;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _syncUserProfile(String token, {http.Client? client}) async {
    try {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/users/me');
      final headers = {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };
      final res = await (client != null ? client.get(uri, headers: headers) : http.get(uri, headers: headers))
          .timeout(AppConfig.networkTimeout);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
        if (data is Map<String, dynamic>) {
          final photo =
              (data['foto_profil'] ?? data['foto_url'] ?? '').toString().trim();
          if (photo.isNotEmpty) {
            AuthSession.instance.updatePhotoUrl(photo);
          }
          final verif = data['status_verifikasi']?.toString();
          if (verif != null && verif.isNotEmpty) {
            AuthSession.instance.updateVerificationStatus(verif);
          }
          AuthSession.instance.updateAcademicIdentity(
            category: data['kategori_pengguna']?.toString(),
            userNim: data['nim']?.toString(),
            userMajor: data['jurusan']?.toString(),
            userCampus: data['asal_kampus']?.toString(),
          );
        }
      }
    } catch (_) {}
  }

  /// Memproses simulasi penarikan dana dan memperbarui riwayat mutasi serta
  /// saldo di seluruh aplikasi secara real-time. Mengembalikan pesan error jika
  /// tidak valid, atau `null` bila berhasil.
  String? simulateWithdraw({
    required int amount,
    required String methodLabel,
    required String destinationAccount,
  }) {
    final trimmedDest = destinationAccount.trim();
    if (trimmedDest.length < 4) {
      return 'Masukkan nomor rekening / e-wallet minimal 4 digit.';
    }
    if (amount <= 0) {
      return 'Nominal penarikan harus lebih dari Rp 0.';
    }
    if (availableBalance <= 0) {
      return 'Saldo pendapatan Anda masih Rp 0. Selesaikan pesanan sebagai penyedia jasa terlebih dahulu.';
    }
    if (amount > availableBalance) {
      return 'Saldo tidak mencukupi (tersedia ${formatRupiah(availableBalance)}).';
    }

    _withdrawnTotal += amount;
    _withdrawals.insert(
      0,
      WalletMutation(
        title: 'Penarikan Dana (Simulasi)',
        amountLabel: '-${formatRupiah(amount)}',
        note: '$methodLabel · $trimmedDest · Baru saja',
      ),
    );
    notifyListeners();
    return null;
  }

  /// Mereset seluruh state keuangan saat logout atau ganti akun.
  void resetForLogout() {
    _activeUserId = null;
    _earnedBalance = 0;
    _withdrawnTotal = 0;
    _escrowHeld = 0;
    _activeOrderCount = 0;
    _myServiceCount = 0;
    _syncedOnce = false;
    _refreshing = false;
    _withdrawals.clear();
    _orderMutations = const [];
    _serverWalletBalance = null;
    _serverMutations = null;
    notifyListeners();
  }
}
