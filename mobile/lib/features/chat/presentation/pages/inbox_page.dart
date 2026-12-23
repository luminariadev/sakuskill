import 'dart:async';
import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/demo/demo_data.dart';
import '../../../../core/di/app_dependencies.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/initials_avatar.dart';
import '../../../../core/widgets/saku_icon.dart';
import '../../../../core/widgets/saku_sheets.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../auth/data/auth_session.dart';
import '../../../barter/data/models/barter_model.dart';
import '../../../discovery/presentation/widgets/discovery_filters.dart';
import '../../../escrow/data/models/escrow_order_model.dart';

/// Figma "8 · Pesan & diskusi" — tab Chat.
/// Mengelompokkan pesan per lawan transaksi (1 nama = 1 entri inbox) lengkap
/// dengan gelembung jumlah pesan di sisi kanan, dan tanpa riwayat palsu pada
/// akun baru di mode live.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  static String? _cachedUserId;
  static String? _cachedToken;
  static List<EscrowOrderModel> _cachedOrders = const [];
  static List<BarterAgreementModel> _cachedBarters = const [];
  static DateTime? _cachedAt;

  static List<EscrowOrderModel> cachedOrdersFor(String? userId, String? token) {
    if (userId != null &&
        token != null &&
        userId == _cachedUserId &&
        token == _cachedToken) {
      return _cachedOrders;
    }
    return const [];
  }

  static List<BarterAgreementModel> cachedBartersFor(
    String? userId,
    String? token,
  ) {
    if (userId != null &&
        token != null &&
        userId == _cachedUserId &&
        token == _cachedToken) {
      return _cachedBarters;
    }
    return const [];
  }

  static void updateCache({
    required String? userId,
    required String? token,
    required List<EscrowOrderModel> orders,
    required List<BarterAgreementModel> barters,
  }) {
    if (userId == null || token == null) return;
    _cachedUserId = userId;
    _cachedToken = token;
    _cachedOrders = orders;
    _cachedBarters = barters;
    _cachedAt = DateTime.now();
  }

  static Future<void> preload(AppDependencies deps) async {
    if (AppConfig.useMockData) return;
    final token = AuthSession.instance.accessToken;
    final uid = AuthSession.instance.userId;
    if (token == null || token.isEmpty || uid == null || uid.isEmpty) return;
    if (uid == _cachedUserId &&
        token == _cachedToken &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < const Duration(seconds: 20)) {
      return;
    }
    try {
      final results = await Future.wait([
        deps.escrowRepository.fetchMyOrders(peran: ''),
        deps.barterDataSource
            .listMyBarters()
            .catchError((_) => const <BarterAgreementModel>[]),
      ]);
      final ordRes = results[0] as dynamic;
      final barters = results[1] as List<BarterAgreementModel>;
      if (!ordRes.isFallback) {
        updateCache(
          userId: uid,
          token: token,
          orders: (ordRes.data as List<EscrowOrderModel>),
          barters: barters,
        );
      }
    } catch (_) {}
  }

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  ConversationKind? _filter;
  List<EscrowOrderModel> _liveOrders = const [];
  List<BarterAgreementModel> _liveBarters = const [];
  final Map<String, int> _messageCountByOrder = {};
  final Map<String, String> _lastMessageByOrder = {};
  final Map<String, int> _messageCountByBarter = {};
  final Map<String, String> _lastMessageByBarter = {};
  final Set<String> _readLocally = {};
  bool _loading = false;
  bool _initialized = false;
  Timer? _pollTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final uid = AuthSession.instance.userId;
    final token = AuthSession.instance.accessToken;
    final cachedOrders = InboxPage.cachedOrdersFor(uid, token);
    final cachedBarters = InboxPage.cachedBartersFor(uid, token);
    if (cachedOrders.isNotEmpty || cachedBarters.isNotEmpty) {
      _applyLoadedData(cachedOrders, cachedBarters, updateState: false);
      _loadConversations(silent: true);
    } else {
      _loadConversations();
    }
    _pollTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) {
        if (!mounted || !TickerMode.of(context)) return;
        _loadConversations(silent: true);
      },
    );
  }

  void _applyLoadedData(
    List<EscrowOrderModel> orders,
    List<BarterAgreementModel> barters, {
    bool updateState = true,
  }) {
    final seen = <String>{};
    final combined = <EscrowOrderModel>[];
    for (final order in orders) {
      if (seen.add(order.orderId)) {
        combined.add(order);
      }
    }
    combined.sort((a, b) {
      final da = a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });

    void assign() {
      _liveOrders = combined;
      _liveBarters = barters;
      for (final o in combined) {
        final key = 'order:${o.orderId}';
        if (o.unreadCount == 0) {
          _readLocally.remove(key);
        }
        _messageCountByOrder[o.orderId] =
            _readLocally.contains(key) ? 0 : o.unreadCount;
        final lastText = (o.lastMessageText ?? '').trim();
        if (lastText.isNotEmpty) {
          _lastMessageByOrder[o.orderId] = lastText;
        }
      }
      for (final b in barters) {
        final key = 'barter:${b.id}';
        if (b.unreadCount == 0) {
          _readLocally.remove(key);
        }
        _messageCountByBarter[b.id] =
            _readLocally.contains(key) ? 0 : b.unreadCount;
        final lastText = (b.lastMessageText ?? '').trim();
        if (lastText.isNotEmpty) {
          _lastMessageByBarter[b.id] = lastText;
        }
      }
    }

    if (updateState && mounted) {
      setState(assign);
    } else {
      assign();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _markOpenedLocally(
    List<String> orderIds, {
    String? barterId,
  }) {
    if (!mounted) return;
    final deps = AppScope.of(context);
    setState(() {
      for (final id in orderIds) {
        _readLocally.add('order:$id');
        _messageCountByOrder[id] = 0;
        unawaited(deps.escrowRepository.markOrderMessagesRead(id));
      }
      if (barterId != null && barterId.isNotEmpty) {
        _readLocally.add('barter:$barterId');
        _messageCountByBarter[barterId] = 0;
        unawaited(deps.barterDataSource.markMessagesRead(barterId));
      }
    });
  }

  Future<void> _loadConversations({bool silent = false}) async {
    if (AppConfig.useMockData) return;
    final token = AuthSession.instance.accessToken;
    final uid = AuthSession.instance.userId;
    if (token == null || token.isEmpty) return;

    if (!silent && mounted && _liveOrders.isEmpty && _liveBarters.isEmpty) {
      setState(() => _loading = true);
    }
    try {
      final deps = AppScope.of(context);
      final repo = deps.escrowRepository;
      // Keduanya diminta bersamaan, tapi pesanan ditampilkan begitu tiba
      // tanpa menunggu barter (QA 2 #3: Chat terasa lama).
      final bartersFuture = deps.barterDataSource
          .listMyBarters()
          .catchError((_) => const <BarterAgreementModel>[]);
      final ordRes = await repo.fetchMyOrders(peran: '');
      if (!mounted) return;

      List<EscrowOrderModel>? orders;
      if (!ordRes.isFallback) {
        orders = ordRes.data;
        _applyLoadedData(orders, _liveBarters);
        if (!silent) setState(() => _loading = false);
      }

      final barters = await bartersFuture;
      if (!mounted) return;
      if (orders != null) {
        InboxPage.updateCache(
          userId: uid,
          token: token,
          orders: orders,
          barters: barters,
        );
        _applyLoadedData(orders, barters);
      }
    } catch (_) {
      // Pertahankan state terakhir jika offline
    } finally {
      if (!silent && mounted) setState(() => _loading = false);
    }
  }

  String _opponentKeyFor(EscrowOrderModel order) {
    final myId = AuthSession.instance.userId?.trim();
    if (myId != null && myId.isNotEmpty) {
      if (order.pelangganId == myId &&
          (order.penyediaId?.trim().isNotEmpty ?? false)) {
        return order.penyediaId!.trim();
      }
      if (order.penyediaId == myId &&
          (order.pelangganId?.trim().isNotEmpty ?? false)) {
        return order.pelangganId!.trim();
      }
    }
    final nameKey = (order.namaLawanTransaksi ?? '').trim().toLowerCase();
    return nameKey.isNotEmpty ? nameKey : order.orderId;
  }

  List<_InboxItem> _buildItems() {
    final items = <_InboxItem>[];
    final now = DateTime.now();

    // 1. Kelompokkan semua order real berdasarkan lawan transaksi (1 nama = 1 baris)
    final grouped = <String, List<EscrowOrderModel>>{};
    for (final order in _liveOrders) {
      final key = _opponentKeyFor(order);
      grouped.putIfAbsent(key, () => []).add(order);
    }

    for (final orders in grouped.values) {
      final latest = orders.first;
      final opponentName = latest.opponentDisplayName(null, 'Pengguna SakuSkill');
      final roleLabel = latest.opponentRoleLabel();

      var totalMessages = 0;
      for (final o in orders) {
        totalMessages += _messageCountByOrder[o.orderId] ?? 0;
      }

      final latestSnippet = _lastMessageByOrder[latest.orderId] ??
          (latest.deskripsiBrief?.isNotEmpty == true
              ? latest.deskripsiBrief!
              : 'Ketuk untuk membuka ruang diskusi & kesepakatan pesanan.');

      items.add(
        _InboxItem(
          kind: ConversationKind.escrow,
          name: opponentName,
          subtitle: orders.length > 1
              ? '${orders.length} Transaksi · ${latest.kodePesanan}'
              : '$roleLabel · ${latest.kodePesanan}',
          contextLabel: orders.length > 1
              ? '${latest.judulLayanan} (+${orders.length - 1} lainnya)'
              : '${latest.judulLayanan} · ${latest.isInquiry ? 'Belum Diajukan' : latest.statusPesanan}',
          lastMessage: latestSnippet,
          time: latest.lastMessageAt != null
              ? formatRelativeTime(latest.lastMessageAt!.toLocal())
              : (latest.isInquiry ? 'Diskusi Awal' : latest.statusPesanan),
          messageCount: totalMessages,
          orders: orders,
          online: orders.any((o) => o.isLawanOnline()),
          sortAt: latest.lastMessageAt,
          photoUrl: latest.fotoProfilLawanTransaksi,
        ),
      );
    }

    // 1b. Kontrak Smart Barter real
    final myId = (AuthSession.instance.userId ?? '').trim().toLowerCase();
    for (final b in _liveBarters) {
      final isInitiator = myId == b.pengajuId.trim().toLowerCase();
      final partner = isInitiator ? b.namaPenerima : b.namaPengaju;
      final partnerName =
          partner.trim().isNotEmpty ? partner.trim() : 'Mitra Barter';
      final shortId =
          b.id.substring(0, b.id.length > 8 ? 8 : b.id.length).toUpperCase();
      final count = _messageCountByBarter[b.id] ?? 0;
      final lastMsg = _lastMessageByBarter[b.id] ??
          'Ketuk untuk membuka ruang diskusi Smart Barter.';

      items.add(
        _InboxItem(
          kind: ConversationKind.barter,
          name: partnerName,
          subtitle: 'Smart Barter · #BTR-$shortId',
          contextLabel:
              '${b.deskripsiJasaPengaju} ⇄ ${b.deskripsiJasaPenerima}',
          lastMessage: lastMsg,
          time: b.lastMessageAt != null
              ? formatRelativeTime(b.lastMessageAt!.toLocal())
              : b.status,
          messageCount: count,
          barter: b,
          sortAt: b.lastMessageAt,
          photoUrl: b.partnerAvatarUrl(myId),
        ),
      );
    }

    items.sort((a, b) {
      final da = a.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.sortAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });

    // 2. Demo data HANYA ditampilkan pada mode mock/unit test (`AppConfig.useMockData`),
    // tidak pernah ditampilkan kepada akun nyata pada mode live.
    if (AppConfig.useMockData) {
      for (final c in DemoData.conversations) {
        if (c.kind == ConversationKind.escrow && _liveOrders.isNotEmpty) {
          continue;
        }
        String dynamicTime;
        if (c.kind == ConversationKind.escrow) {
          dynamicTime =
              formatRelativeTime(now.subtract(const Duration(minutes: 8)));
        } else if (c.kind == ConversationKind.barter) {
          dynamicTime =
              formatRelativeTime(now.subtract(const Duration(hours: 3)));
        } else {
          dynamicTime =
              formatRelativeTime(now.subtract(const Duration(days: 2)));
        }

        items.add(
          _InboxItem(
            kind: c.kind,
            name: c.name,
            subtitle: c.subtitle,
            contextLabel: c.contextLabel,
            lastMessage: c.lastMessage,
            time: dynamicTime,
            messageCount: c.unread,
          ),
        );
      }
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final all = _buildItems();
    int count(ConversationKind k) => all.where((c) => c.kind == k).length;
    final visible =
        _filter == null ? all : all.where((c) => c.kind == _filter).toList();

    return Scaffold(
      backgroundColor: AppColors.canvasLight,
      body: SafeArea(
        bottom: false,
        // Tarik daftar ke bawah untuk menyegarkan (pengganti tombol refresh).
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _loadConversations,
          child: ListView(
            // Tetap bisa ditarik walau daftar chat pendek.
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 116),
            children: [
              const PageHeader(
                'Pesan & Diskusi',
                subtitle: 'Tarik ke bawah untuk memperbarui daftar chat.',
              ),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    FilterChipPill(
                      label: 'Semua (${all.length})',
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    FilterChipPill(
                      key: const Key('inbox-escrow'),
                      label:
                          'Pesanan Jasa (${count(ConversationKind.escrow)})',
                      selected: _filter == ConversationKind.escrow,
                      onTap: () =>
                          setState(() => _filter = ConversationKind.escrow),
                    ),
                    FilterChipPill(
                      label:
                          'Smart Barter (${count(ConversationKind.barter)})',
                      selected: _filter == ConversationKind.barter,
                      onTap: () =>
                          setState(() => _filter = ConversationKind.barter),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (_loading && _liveOrders.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (visible.isEmpty)
                const SakuCard(
                  child: Text(
                    'Belum ada percakapan. Mulai diskusi langsung dari halaman Detail Layanan atau ajukan pesanan terlebih dahulu.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 18 / 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              else
                AnimatedSwitcher(
                  duration: SakuMotion.base,
                  child: Column(
                    key: ValueKey('${_filter}_${_liveOrders.length}_${all.length}'),
                    spacing: 14,
                    children: [
                      for (var i = 0; i < visible.length; i++)
                        FadeSlideIn(
                          index: i,
                          child: _ConversationCard(
                            item: visible[i],
                            messageCountByOrder: _messageCountByOrder,
                            onOpenedOrder: (id) => _markOpenedLocally([id]),
                            onOpenedBarter: (id) =>
                                _markOpenedLocally(const [], barterId: id),
                            onReturned: () => _loadConversations(silent: true),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InboxItem {
  const _InboxItem({
    required this.kind,
    required this.name,
    required this.subtitle,
    required this.lastMessage,
    required this.time,
    this.contextLabel,
    this.messageCount = 0,
    this.orders = const [],
    this.barter,
    this.online = false,
    this.sortAt,
    this.photoUrl,
  });

  /// Lawan chat aktif ≤ 2 menit terakhir (data dari server; lihat
  /// docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md).
  final bool online;
  final ConversationKind kind;
  final String name;
  final String subtitle;
  final String? contextLabel;
  final String lastMessage;
  final String time;
  final int messageCount;
  final List<EscrowOrderModel> orders;
  final BarterAgreementModel? barter;
  final DateTime? sortAt;
  final String? photoUrl;
}

class _ConversationCard extends StatelessWidget {
  const _ConversationCard({
    required this.item,
    required this.messageCountByOrder,
    required this.onOpenedOrder,
    required this.onOpenedBarter,
    required this.onReturned,
  });

  final _InboxItem item;
  final Map<String, int> messageCountByOrder;
  final void Function(String orderId) onOpenedOrder;
  final void Function(String barterId) onOpenedBarter;
  final VoidCallback onReturned;

  Future<void> _openConversation(BuildContext context) async {
    if (item.orders.length > 1) {
      final selectedOrder = await showSakuSheet<EscrowOrderModel>(
        context,
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(
              'Pilih Transaksi dengan ${item.name}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            for (final o in item.orders)
              SakuCard(
                padding: const EdgeInsets.all(12),
                onTap: () => Navigator.of(ctx).pop(o),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          Text(
                            o.judulLayanan,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            '${o.kodePesanan} · ${o.isInquiry ? 'Belum Diajukan (Diskusi)' : o.statusPesanan}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if ((messageCountByOrder[o.orderId] ?? 0) > 0)
                      _NumericBubble(count: messageCountByOrder[o.orderId]!),
                  ],
                ),
              ),
          ],
        ),
      );

      if (selectedOrder != null && context.mounted) {
        onOpenedOrder(selectedOrder.orderId);
        await Navigator.of(context).pushNamed(
          AppRoutes.orderChat,
          arguments: selectedOrder,
        );
        onReturned();
      }
      return;
    }

    if (item.kind == ConversationKind.escrow && item.orders.isNotEmpty) {
      onOpenedOrder(item.orders.first.orderId);
    } else if (item.kind == ConversationKind.barter && item.barter != null) {
      onOpenedBarter(item.barter!.id);
    }

    final route = switch (item.kind) {
      ConversationKind.escrow => AppRoutes.orderChat,
      ConversationKind.barter => AppRoutes.barterChat,
      ConversationKind.support => AppRoutes.helpCenter,
    };

    final args = switch (item.kind) {
      ConversationKind.escrow =>
        item.orders.isNotEmpty ? item.orders.first : null,
      ConversationKind.barter => item.barter,
      ConversationKind.support => null,
    };

    await Navigator.of(context).pushNamed(
      route,
      arguments: args,
    );
    onReturned();
  }

  @override
  Widget build(BuildContext context) {
    final isBarter = item.kind == ConversationKind.barter;
    final tagBg = isBarter ? AppColors.barterSurface : AppColors.escrowSurface;
    final tagFg = isBarter ? AppColors.barterText : AppColors.escrowText;

    return SakuCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _openConversation(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          PersonRow(
            name: item.name,
            subtitle: item.subtitle,
            leading: item.kind == ConversationKind.support
                ? const ClayIconBadge(
                    size: 40,
                    radius: 12,
                    tint: AppColors.primary,
                    child: SakuIcon(
                      SakuIcons.shield,
                      size: 20,
                      color: AppColors.primary,
                    ),
                  )
                : InitialsAvatar(
                    name: item.name,
                    photoUrl: item.photoUrl,
                    size: 42,
                  ),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 5,
              children: [
                if (item.online)
                  const Text(
                    'Online',
                    key: Key('inbox-online'),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                Text(
                  item.time,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 14 / 10.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTypography.tabular,
                    color: item.messageCount > 0
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
                if (item.messageCount > 0)
                  _NumericBubble(count: item.messageCount),
              ],
            ),
          ),
          if (item.contextLabel != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: tagBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                item.contextLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  height: 14 / 10,
                  letterSpacing: 0.3,
                  fontWeight: FontWeight.w700,
                  color: tagFg,
                ),
              ),
            ),
          Text(
            item.lastMessage,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 18 / 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _NumericBubble extends StatelessWidget {
  const _NumericBubble({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.primaryLight, AppColors.primary],
        ),
        borderRadius: AppRadius.pillBr,
        boxShadow: AppShadows.flat,
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          height: 13 / 11,
          fontWeight: FontWeight.w800,
          fontFeatures: AppTypography.tabular,
          color: Colors.white,
        ),
      ),
    );
  }
}
