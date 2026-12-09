import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/map/cached_tile_provider.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/utils/geo.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/widgets/saku_icon.dart';
import '../../../../core/widgets/saku_surfaces.dart';
import '../../../../core/widgets/state_views.dart';
import '../../domain/entities/discovery_filter.dart';
import '../../domain/entities/service_listing.dart';
import '../controllers/discovery_controller.dart';
import '../controllers/discovery_scope.dart';
import '../widgets/campus_map_widgets.dart';
import '../widgets/discovery_filters.dart';

LatLng _toLatLng(GeoPoint p) => LatLng(p.latitude, p.longitude);

/// Figma "02 · Explore campus" — peta kampus OpenStreetMap (flutter_map)
/// dengan lingkaran radius, marker talenta, dan kartu pratinjau.
class CampusMapPage extends StatefulWidget {
  const CampusMapPage({super.key, this.enableTileNetwork = true});

  final bool enableTileNetwork;

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage> {
  final MapController _map = MapController();
  final CachedTileProvider _tileProvider = CachedTileProvider();
  final TextEditingController _search = TextEditingController();
  final PageController _cardPager = PageController();
  bool _mapReady = false;
  int? _fittedRadius;
  String? _lastSyncedSelectedId;

  @override
  void dispose() {
    _search.dispose();
    _cardPager.dispose();
    _map.dispose();
    super.dispose();
  }

  /// Batas kamera agar seluruh lingkaran radius terlihat.
  CameraFit _radiusFit(DiscoveryFilter filter) {
    final origin = filter.origin;
    final r = filter.radiusMeters.toDouble();
    final dLat = r / 111320;
    final dLng = r / (111320 * math.cos(origin.latitude * math.pi / 180));
    return CameraFit.bounds(
      bounds: LatLngBounds(
        LatLng(origin.latitude - dLat, origin.longitude - dLng),
        LatLng(origin.latitude + dLat, origin.longitude + dLng),
      ),
      padding: const EdgeInsets.fromLTRB(24, 150, 24, 235),
    );
  }

  /// Zoom agar seluruh lingkaran radius terlihat.
  void _fitRadius(DiscoveryFilter filter) {
    if (!_mapReady) return;
    _fittedRadius = filter.radiusMeters;
    _map.fitCamera(_radiusFit(filter));
  }

  void _focus(
    ServiceListing listing,
    List<ServiceListing> visible, {
    LatLng? markerPoint,
  }) {
    final controller = DiscoveryScope.read(context);
    controller.selectListing(listing.id);
    _lastSyncedSelectedId = listing.id;
    final idx = visible.indexWhere((l) => l.id == listing.id);
    if (idx >= 0 && _cardPager.hasClients) {
      final currentPage = _cardPager.page?.round();
      if (currentPage != idx) {
        _cardPager.animateToPage(
          idx,
          duration: SakuMotion.base,
          curve: SakuMotion.curve,
        );
      }
    }
    final target =
        markerPoint ?? (listing.location != null ? _toLatLng(listing.location!) : null);
    if (_mapReady && target != null) {
      _map.move(target, _map.camera.zoom);
    }
  }

  /// Memberi sebaran spiral ringan (~24 m) untuk marker dengan koordinat persis
  /// sama agar seluruh penyedia jasa di area yang sama terlihat & dapat diketuk.
  Map<String, LatLng> _spreadPositions(List<ServiceListing> items) {
    final buckets = <String, List<ServiceListing>>{};
    for (final l in items) {
      final p = l.location;
      if (p == null) continue;
      final key =
          '${p.latitude.toStringAsFixed(5)}:${p.longitude.toStringAsFixed(5)}';
      buckets.putIfAbsent(key, () => []).add(l);
    }
    final positions = <String, LatLng>{};
    for (final group in buckets.values) {
      if (group.length == 1) {
        positions[group.first.id] = _toLatLng(group.first.location!);
        continue;
      }
      for (var i = 0; i < group.length; i++) {
        final base = group[i].location!;
        final angle = (2 * math.pi * i) / group.length;
        const meters = 26.0;
        final dLat = (meters * math.sin(angle)) / 111320;
        final dLng = (meters * math.cos(angle)) /
            (111320 * math.cos(base.latitude * math.pi / 180));
        positions[group[i].id] =
            LatLng(base.latitude + dLat, base.longitude + dLng);
      }
    }
    return positions;
  }

  List<ServiceListing> _visible(DiscoveryController c) {
    final q = _search.text.trim().toLowerCase();
    final all = c.mappableListings;
    if (q.isEmpty) return all;
    return all
        .where((l) =>
            l.providerName.toLowerCase().contains(q) ||
            l.title.toLowerCase().contains(q) ||
            l.category.toLowerCase().contains(q))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = DiscoveryScope.of(context);
    final filter = controller.filter;
    final visible = _visible(controller);
    final selected = controller.selectedListing;
    final origin = _toLatLng(filter.origin);
    final markerPositions = _spreadPositions(visible);

    if (selected != null && selected.id != _lastSyncedSelectedId) {
      final idx = visible.indexWhere((l) => l.id == selected.id);
      if (idx >= 0) {
        _lastSyncedSelectedId = selected.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _cardPager.hasClients) {
            final current = _cardPager.page?.round();
            if (current != idx) {
              _cardPager.jumpToPage(idx);
            }
          }
        });
      }
    }

    // Sesuaikan zoom saat radius diganti dari tab mana pun.
    if (_mapReady && _fittedRadius != filter.radiusMeters) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRadius(DiscoveryScope.read(context).filter);
      });
    }

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: origin,
                initialZoom: 14,
                // Langsung di zoom akhir (bukan 15.5 lalu pindah) supaya tile
                // yang diminta pertama kali sudah yang benar.
                initialCameraFit: _radiusFit(filter),
                minZoom: 12,
                maxZoom: 19,
                backgroundColor: AppColors.mapGreenDesign,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: () {
                  _mapReady = true;
                  _fitRadius(DiscoveryScope.read(context).filter);
                },
                onTap: (_, __) => FocusScope.of(context).unfocus(),
              ),
              children: [
                if (widget.enableTileNetwork)
                  TileLayer(
                    urlTemplate: AppConfig.mapTileUrl,
                    subdomains: AppConfig.mapTileSubdomains,
                    tileProvider: _tileProvider,
                    tileDisplay: const TileDisplay.instantaneous(),
                    keepBuffer: 3,
                    retinaMode: false,
                    userAgentPackageName: AppConfig.osmUserAgent,
                    maxZoom: 19,
                  ),
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: origin,
                      radius: filter.radiusMeters.toDouble(),
                      useRadiusInMeter: true,
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderColor: AppColors.primary.withValues(alpha: 0.6),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(origin.latitude + 0.0032, origin.longitude),
                      width: 150,
                      height: 52,
                      child: const CampusMapLabel(),
                    ),
                    Marker(
                      point: origin,
                      width: 17,
                      height: 17,
                      child: const OriginDot(),
                    ),
                    for (final l in visible)
                      if (l.id != selected?.id)
                        Marker(
                          point: markerPositions[l.id] ?? _toLatLng(l.location!),
                          width: talentMarkerSize.width,
                          height: talentMarkerSize.height,
                          child: TalentMarker(
                            listing: l,
                            selected: false,
                            onTap: () => _focus(
                              l,
                              visible,
                              markerPoint: markerPositions[l.id],
                            ),
                          ),
                        ),
                    if (selected != null &&
                        visible.any((l) => l.id == selected.id) &&
                        selected.location != null)
                      Marker(
                        point: markerPositions[selected.id] ??
                            _toLatLng(selected.location!),
                        width: talentMarkerSize.width,
                        height: talentMarkerSize.height,
                        child: TalentMarker(
                          listing: selected,
                          selected: true,
                          onTap: () => _focus(
                            selected,
                            visible,
                            markerPoint: markerPositions[selected.id],
                          ),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    MediaQuery.paddingOf(context).bottom +
                        (selected != null ? 218 : 14),
                  ),
                  child: const SimpleAttributionWidget(
                    source: Text(
                      AppConfig.mapAttribution,
                      style: TextStyle(fontSize: 9.5),
                    ),
                    alignment: Alignment.bottomLeft,
                  ),
                ),
              ],
            ),
          ),

          // ---- Kontrol atas: pencarian + radius (Figma "Explore Cibiru")
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SakuGlassContainer(
                      radius: 999,
                      blur: 0,
                      tint: Colors.white.withValues(alpha: 0.94),
                      borderColor: AppColors.glassBorder,
                      boxShadow: AppShadows.card,
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          key: const Key('map-search-input'),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 12),
                          // expands: dekorasi mengisi tinggi 46.
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.center,
                          decoration: const InputDecoration(
                            hintText: 'Cari talenta atau lowongan sekitar Anda...',
                            hintStyle: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                            filled: false,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            prefixIcon: Padding(
                              padding: EdgeInsets.only(left: 14, right: 10),
                              child: SakuIcon(
                                SakuIcons.search,
                                size: 20,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            prefixIconConstraints:
                                BoxConstraints(minWidth: 44, minHeight: 20),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    RadiusPills(
                      value: filter.radiusMeters,
                      onChanged: controller.setRadius,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: FilterChipPill(
                            key: const Key('map-kind-offer'),
                            label: 'Talenta Penyedia Jasa',
                            selected: filter.kind == ListingKind.offer,
                            onTap: () => controller.setKind(
                              filter.kind == ListingKind.offer
                                  ? null
                                  : ListingKind.offer,
                            ),
                          ),
                        ),
                        Expanded(
                          child: FilterChipPill(
                            key: const Key('map-kind-request'),
                            label: 'Permintaan Kebutuhan',
                            selected: filter.kind == ListingKind.request,
                            onTap: () => controller.setKind(
                              filter.kind == ListingKind.request
                                  ? null
                                  : ListingKind.request,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (controller.isLoading) ...[
                      const SizedBox(height: 8),
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                    if (controller.isFallback) ...[
                      const SizedBox(height: 8),
                      const OfflineDataBanner(),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // ---- Kontrol bawah: recenter + kartu pratinjau -------------------
          Positioned(
            left: 20,
            right: 20,
            bottom: MediaQuery.paddingOf(context).bottom + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MapCircleButton(
                  tooltip: 'Kembali ke kampus',
                  icon: Icons.my_location_rounded,
                  onPressed: () => _fitRadius(filter),
                ),
                const SizedBox(height: 10),
                // Kartu talenta berganti dengan fade + geser naik 8%.
                AnimatedSwitcher(
                  duration: SakuMotion.base,
                  switchInCurve: SakuMotion.curve,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.08),
                        end: Offset.zero,
                      ).animate(a),
                      child: child,
                    ),
                  ),
                  child: _bottomContent(controller, visible, selected),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomContent(
    DiscoveryController controller,
    List<ServiceListing> visible,
    ServiceListing? selected,
  ) {
    if (visible.isNotEmpty) {
      final selectedIdx = selected != null
          ? visible.indexWhere((l) => l.id == selected.id).clamp(0, visible.length - 1)
          : 0;
      final radiusText = compactDistance(controller.filter.radiusMeters.toDouble());

      return Column(
        key: ValueKey('deck-${visible.length}-${controller.filter.kind}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.glassBorder),
                boxShadow: AppShadows.card,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    visible.length > 1
                        ? '${selectedIdx + 1} dari ${visible.length} di radius $radiusText · Geser'
                        : '1 ditemukan di radius $radiusText',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (visible.length > 1) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      key: const Key('map-prev-card'),
                      onTap: selectedIdx > 0
                          ? () => _focus(visible[selectedIdx - 1], visible)
                          : null,
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 18,
                        color: selectedIdx > 0
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                    ),
                    InkWell(
                      key: const Key('map-next-card'),
                      onTap: selectedIdx < visible.length - 1
                          ? () => _focus(visible[selectedIdx + 1], visible)
                          : null,
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: selectedIdx < visible.length - 1
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(
            height: 220,
            child: PageView.builder(
              controller: _cardPager,
              itemCount: visible.length,
              onPageChanged: (idx) {
                if (idx >= 0 && idx < visible.length) {
                  final item = visible[idx];
                  _lastSyncedSelectedId = item.id;
                  DiscoveryScope.read(context).selectListing(item.id);
                }
              },
              itemBuilder: (_, idx) {
                final item = visible[idx];
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: TalentPreviewCard(
                    key: ValueKey('preview-${item.id}'),
                    listing: item,
                    onOpenDetail: () => Navigator.of(context).pushNamed(
                      AppRoutes.serviceDetail,
                      arguments: item,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    if (!controller.isLoading && visible.isEmpty) {
      final msg = controller.filter.kind == ListingKind.request
          ? 'Belum ada permintaan kebutuhan di radius ini. Ketuk "Talenta Penyedia Jasa" atau perbesar radius.'
          : 'Tidak ada talenta di radius ini. Coba perbesar radius.';
      return Container(
        key: const ValueKey('empty'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: AppColors.cardSurface,
          borderRadius: AppRadius.cardBr,
          boxShadow: AppShadows.flat,
        ),
        child: Text(
          msg,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }
    return const SizedBox.shrink(key: ValueKey('none'));
  }
}
