import 'package:flutter/material.dart';

import '../../../../core/di/app_dependencies.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/geo.dart';
import '../../../../core/widgets/initials_avatar.dart';
import '../../../../core/widgets/saku_buttons.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../escrow/data/datasources/escrow_remote_data_source.dart';
import '../../../escrow/data/models/escrow_order_model.dart';
import '../../domain/entities/service_listing.dart';
import 'service_card.dart';

/// Membuka ruang chat order asli berdasarkan [listing]:
/// 1. Cari order aktif milik pengguna untuk `listing.id` (atau nama penyedia).
/// 2. Jika belum ada, buat pesanan awal (`requested`) di backend agar room chat tersimpan.
Future<void> openDirectOrderChat(
  BuildContext context,
  ServiceListing listing,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final repo = AppScope.of(context).escrowRepository;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );

  EscrowOrderModel? targetOrder;
  try {
    final both = await Future.wait([
      repo.fetchMyOrders(peran: 'pelanggan'),
      repo.fetchMyOrders(peran: 'penyedia'),
    ]);
    final allOrders = [...both[0].data, ...both[1].data];
    const terminalStatuses = {'completed', 'rejected', 'cancelled'};

    // Hanya pesanan aktif untuk JASA INI. Dulu pesanan lain dengan nama
    // penyedia yang sama juga dianggap cocok, sehingga chat "desain baju"
    // membuka draft "Desain Banner UMKM" milik penyedia yang sama.
    final active = allOrders.where(
      (o) => !terminalStatuses.contains(o.statusKode.toLowerCase()),
    );
    for (final o in active) {
      if (o.listingId != null && o.listingId == listing.id) {
        targetOrder = o;
        break;
      }
    }

    if (targetOrder == null && !listing.offerType.acceptsPayment) {
      if (navigator.canPop()) navigator.pop();
      navigator.pushNamed(AppRoutes.proposeBarter, arguments: listing);
      return;
    }

    if (targetOrder == null && listing.id.isNotEmpty) {
      final createdRes = await repo.createOrder(
        listingId: listing.id,
        deskripsiKebutuhan: 'Diskusi brief awal: ${listing.title}',
        hargaDisepakati: listing.price?.round() ?? 50000,
        durasiHari: listing.deliveryDays ?? 3,
        catatanKlien: 'Memulai diskusi melalui Chat Langsung.',
      );
      if (!createdRes.isFallback) {
        targetOrder = createdRes.data;
      }
    }
  } on EscrowException catch (e) {
    if (navigator.canPop()) navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(e.message),
        backgroundColor: Colors.red.shade700,
      ),
    );
    return;
  } catch (_) {
    // Bila mode demo / offline, lanjut ke fallback
  }

  if (navigator.canPop()) navigator.pop();
  navigator.pushNamed(
    AppRoutes.orderChat,
    arguments: targetOrder ?? listing,
  );
}

/// Jarak ringkas tanpa spasi, mis. "600m" / "1.2km".
String compactDistance(double meters) =>
    formatDistance(meters).replaceAll(' ', '');

/// Ukuran marker talenta ringkas agar pin tidak mudah bertumpuk.
const Size talentMarkerSize = Size(112, 28);

/// Marker pill di peta (Figma "6 · Explore Cibiru"): hijau untuk penyedia
/// jasa, biru untuk permintaan kebutuhan; teks putih 10.5/700 "Nama · jarak".
/// Selalu memakai border halo putih agar tetap terbaca saat bertumpuk.
class TalentMarker extends StatelessWidget {
  const TalentMarker({
    super.key,
    required this.listing,
    required this.selected,
    required this.onTap,
  });

  final ServiceListing listing;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final firstName = listing.providerName.split(' ').first;
    final d = listing.distanceMeters;
    final label = d != null ? '$firstName · ${compactDistance(d)}' : firstName;
    final color = listing.isRequest ? AppColors.escrow : AppColors.primary;

    return Semantics(
      button: true,
      selected: selected,
      label: '${listing.isRequest ? 'Permintaan' : 'Penyedia'} $label',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          SakuMotion.tick();
          onTap();
        },
        child: AnimatedScale(
          scale: selected ? 1.08 : 1,
          duration: SakuMotion.base,
          curve: SakuMotion.curve,
          child: AnimatedContainer(
            duration: SakuMotion.base,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? (listing.isRequest
                      ? AppColors.escrowText
                      : AppColors.primaryPressed)
                  : color,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white,
                width: selected ? 2.2 : 1.5,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.42),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : const [
                      BoxShadow(
                        color: Color(0x220B1512),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                height: 14 / 10.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Label area kampus di atas peta ("UIN SUNAN GUNUNG DJATI").
class CampusMapLabel extends StatelessWidget {
  const CampusMapLabel({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Center(
        child: Text(
          'UIN SUNAN GUNUNG DJATI',
          style: TextStyle(
            fontSize: 10,
            height: 14 / 10,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
            shadows: [Shadow(color: Colors.white, blurRadius: 6)],
          ),
        ),
      ),
    );
  }
}

/// Titik biru "Lokasi Anda" (17px, border putih).
class OriginDot extends StatelessWidget {
  const OriginDot({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.escrow,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x553B82F6), blurRadius: 8, spreadRadius: 3),
        ],
      ),
    );
  }
}

/// Kartu talenta terpilih (Figma "Selected talent card"): padding 16,
/// radius 14, avatar 40, harga 16/700, tombol 42 px.
class TalentPreviewCard extends StatelessWidget {
  const TalentPreviewCard({
    super.key,
    required this.listing,
    required this.onOpenDetail,
  });

  final ServiceListing listing;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final d = listing.distanceMeters;
    final meta = [
      if (d != null) '${compactDistance(d)} dari lokasi Anda',
      if (listing.rating != null)
        '${listing.rating!.toStringAsFixed(1)} ★ (${listing.reviewCount} Ulasan)',
    ].join(' · ');

    return SakuGlassContainer(
      radius: 20,
      blur: 18,
      tint: AppColors.glassFill,
      borderColor: AppColors.glassBorder,
      padding: const EdgeInsets.all(16),
      boxShadow: AppShadows.clayElevated,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            children: [
              InitialsAvatar(
                name: listing.providerName,
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      listing.providerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      listing.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 15 / 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (listing.isRequest)
            Text(
              listing.price != null
                  ? 'Budget ${formatRupiah(listing.price!)}'
                  : 'Budget nego',
              style: const TextStyle(
                fontSize: 16,
                height: 22 / 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            )
          else
            PriceLabel(listing: listing, fontSize: 16, color: AppColors.primary),
          if (meta.isNotEmpty)
            Text(
              meta,
              style: const TextStyle(
                fontSize: 11,
                height: 15 / 11,
                color: AppColors.textSecondary,
              ),
            ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: SakuButton(
                  key: const Key('map-chat'),
                  label: 'Chat Langsung',
                  variant: SakuButtonVariant.outline,
                  height: 42,
                  onPressed: () => openDirectOrderChat(context, listing),
                ),
              ),
              Expanded(
                child: SakuButton(
                  key: const Key('map-open-detail'),
                  label: listing.isRequest ? 'Lihat Kebutuhan' : 'Lihat Detail Jasa',
                  height: 42,
                  onPressed: onOpenDetail,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tombol bulat kaca buram di atas peta (recenter, dll).
class MapCircleButton extends StatelessWidget {
  const MapCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return SakuGlassContainer(
      radius: 999,
      blur: 14,
      tint: AppColors.glassFill,
      borderColor: AppColors.glassBorder,
      boxShadow: AppShadows.card,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.primary),
      ),
    );
  }
}