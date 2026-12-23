import 'package:flutter/foundation.dart';

import '../../../../core/utils/geo.dart';
import '../../../auth/data/auth_session.dart';
import '../../domain/entities/discovery_filter.dart';
import '../../domain/entities/service_category.dart';
import '../../domain/entities/service_listing.dart';
import '../../domain/repositories/discovery_repository.dart';
import '../../domain/usecases/listing_filter.dart';
import '../datasources/discovery_local_data_source.dart';
import '../datasources/discovery_remote_data_source.dart';

/// Strategi: coba API backend → bila gagal (server mati/timeout/format salah)
/// jatuh ke data contoh lokal, lalu terapkan [ListingFilter] di klien supaya
/// perilaku pencarian, kategori & radius konsisten di kedua sumber.
/// Menyimpan cache mentah selama 60 detik sehingga pergantian filter/radius
/// di Beranda, Explore, & Smart Barter terasa instan tanpa membanjiri API.
class DiscoveryRepositoryImpl implements DiscoveryRepository {
  DiscoveryRepositoryImpl({
    required DiscoveryRemoteDataSource remote,
    required DiscoveryLocalDataSource local,
    this.forceLocal = false,
  })  : _remote = remote,
        _local = local;

  final DiscoveryRemoteDataSource _remote;
  final DiscoveryLocalDataSource _local;
  final bool forceLocal;

  static const Duration _cacheTtl = Duration(seconds: 60);
  List<ServiceListing> _cachedRaw = const [];
  int _cachedRadius = 0;
  GeoPoint? _cachedOrigin;
  String? _cachedUserId;
  DateTime? _cachedAt;

  @override
  List<ServiceListing> get cachedListings => _cachedRaw;

  void clearCache() {
    _cachedRaw = const [];
    _cachedRadius = 0;
    _cachedOrigin = null;
    _cachedAt = null;
  }

  bool _canUseCache(DiscoveryFilter filter) {
    if (_cachedRaw.isEmpty || _cachedAt == null || _cachedOrigin == null) {
      return false;
    }
    if ((AuthSession.instance.userId ?? '') != (_cachedUserId ?? '')) {
      return false;
    }
    if (DateTime.now().difference(_cachedAt!) > _cacheTtl) return false;
    if (filter.radiusMeters > _cachedRadius) return false;
    final drift = Haversine.distanceMeters(_cachedOrigin!, filter.origin);
    return drift <= 150;
  }

  @override
  Future<DiscoveryResult> searchNearby(
    DiscoveryFilter filter, {
    bool forceRefresh = false,
  }) async {
    List<ServiceListing> raw;
    var isFallback = false;

    if (forceLocal) {
      raw = _local.getListings();
      _cachedRaw = raw;
      _cachedRadius = 10000;
      _cachedOrigin = filter.origin;
      _cachedAt = DateTime.now();
    } else if (!forceRefresh && _canUseCache(filter)) {
      raw = _cachedRaw;
    } else {
      try {
        final fetchRadius =
            filter.radiusMeters < 3000 ? 3000 : filter.radiusMeters;
        final netFilter = filter.copyWith(radiusMeters: fetchRadius);
        raw = await _remote.fetchNearby(netFilter);
        _cachedRaw = raw;
        _cachedRadius = fetchRadius;
        _cachedOrigin = filter.origin;
        _cachedUserId = AuthSession.instance.userId;
        _cachedAt = DateTime.now();
      } catch (error) {
        debugPrint('[Discovery] API tidak terjangkau, pakai data contoh: $error');
        if (_cachedRaw.isNotEmpty) {
          raw = _cachedRaw;
        } else {
          raw = _local.getListings();
          isFallback = true;
        }
      }
    }

    return DiscoveryResult(
      listings: ListingFilter.apply(raw, filter),
      isFallback: isFallback,
    );
  }

  /// Belum ada endpoint kategori — pakai daftar seed yang sama dengan backend.
  @override
  Future<List<ServiceCategory>> getCategories() async => _local.getCategories();
}
