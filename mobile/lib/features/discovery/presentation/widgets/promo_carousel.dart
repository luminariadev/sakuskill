import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/service_listing.dart';
import '../../domain/usecases/recommended_listings.dart';
import 'discovery_filters.dart';

/// Banner promosi Beranda: 2–3 slide jasa yang disarankan
/// ([RecommendedListings]), bergeser otomatis tiap 5 detik.
/// Ketuk slide → detail layanan.
class PromoCarousel extends StatefulWidget {
  const PromoCarousel({super.key, required this.listings});

  final List<ServiceListing> listings;

  @override
  State<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends State<PromoCarousel> {
  static const _interval = Duration(seconds: 5);
  final _controller = PageController();
  Timer? _timer;
  int _page = 0;

  List<ServiceListing> get _slides => RecommendedListings.pick(widget.listings);

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) {
      final count = _slides.length;
      if (count < 2 || !_controller.hasClients) return;
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      final next = (_page + 1) % count;
      if (reduce) {
        _controller.jumpToPage(next);
      } else {
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    if (_page >= slides.length) _page = 0;

    return Column(
      spacing: 8,
      children: [
        SizedBox(
          // Judul 2 baris + tombol harga butuh ±158 dp; skala dengan ukuran teks
          // sistem supaya tidak "BOTTOM OVERFLOWED" di layar kecil / font besar.
          height: MediaQuery.textScalerOf(context).scale(160),
          child: PageView.builder(
            key: const Key('promo-carousel'),
            controller: _controller,
            itemCount: slides.length,
            onPageChanged: (i) {
              setState(() => _page = i);
              _restartTimer(); // geser manual → jeda penuh sebelum auto lagi
            },
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _PromoSlide(listing: slides[i], tone: i % _tones.length),
            ),
          ),
        ),
        if (slides.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              for (var i = 0; i < slides.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color:
                        i == _page ? AppColors.primary : AppColors.dashedBorder,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Latar per slide (dari token warna, bergantian).
const _tones = [
  (bg: AppColors.deepCanvas, accent: AppColors.accent),
  (bg: AppColors.primaryPressed, accent: AppColors.primarySurface),
  (bg: AppColors.barterText, accent: AppColors.barterSurface),
];

class _PromoSlide extends StatelessWidget {
  const _PromoSlide({required this.listing, required this.tone});

  final ServiceListing listing;
  final int tone;

  @override
  Widget build(BuildContext context) {
    final colors = _tones[tone];
    final rating = listing.rating;
    final price = listing.price;
    final eyebrow = listing.offerType == OfferType.barter
        ? 'SMART BARTER'
        : (rating != null
            ? 'JASA PILIHAN · ★ ${rating.toStringAsFixed(1)}'
            : 'JASA BARU DI SEKITARMU');
    final priceLabel = listing.offerType == OfferType.barter || price == null
        ? 'Tukar keahlian'
        : 'Mulai ${formatRupiah(price)}';

    return Semantics(
      button: true,
      label:
          'Promosi: ${listing.title} oleh ${listing.providerName}, $priceLabel',
      excludeSemantics: true,
      child: Material(
        color: colors.bg,
        borderRadius: AppRadius.cardBr,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context)
              .pushNamed(AppRoutes.serviceDetail, arguments: listing),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      Text(
                        eyebrow,
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w700,
                          color: colors.accent,
                        ),
                      ),
                      Text(
                        listing.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 21 / 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        listing.providerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.bannerBody,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          '$priceLabel  ›',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.bg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 360 ? 84 : 116,
                height: double.infinity,
                child: listing.coverAsset != null
                    ? Image.asset(listing.coverAsset!, fit: BoxFit.cover)
                    : ColoredBox(
                        color: Colors.white.withValues(alpha: 0.08),
                        child: Icon(
                          categoryIcon(_iconKey(listing.category)),
                          size: 44,
                          color: colors.accent,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _iconKey(String category) => switch (category) {
      'Desain' => 'design',
      'Fotografi' => 'photo',
      'Jasa Teknis' => 'tech',
      'Bimbingan Belajar' => 'tutor',
      _ => '',
    };
