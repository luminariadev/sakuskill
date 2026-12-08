import 'package:flutter/foundation.dart';

import '../../../../core/config/app_config.dart';
import '../../../auth/data/auth_session.dart';
import '../../domain/entities/discovery_filter.dart';
import '../../domain/entities/service_category.dart';
import '../../domain/entities/service_listing.dart';
import '../../domain/usecases/discovery_usecases.dart';

enum DiscoveryStatus { initial, loading, success, failure }

/// State management Discovery (ChangeNotifier).
///
/// Satu instance dibagi oleh Home & Explore (peta) lewat `DiscoveryScope`
/// sehingga filter radius/kategori/barter tetap sinkron antar-tab.
/// Halaman pencarian membuat instance sendiri agar kata kunci tidak
/// "bocor" ke feed Home.
class DiscoveryController extends ChangeNotifier {
  DiscoveryController({
    required SearchNearbyServices searchNearby,
    required GetServiceCategories getCategories,
    DiscoveryFilter initialFilter = const DiscoveryFilter(),
  })  : _searchNearby = searchNearby,
        _getCategories = getCategories,
        _filter = initialFilter {
    catalogRevision.addListener(_onCatalogChanged);
  }

  /// Sinyal global saat pengguna menambah, mengubah, atau menghapus jasa milik
  /// sendiri agar Beranda/Explore otomatis memperbarui feed.
  static final ValueNotifier<int> catalogRevision = ValueNotifier<int>(0);

  static void notifyCatalogChanged() {
    catalogRevision.value++;
  }

  void _onCatalogChanged() {
    if (_disposed || _status == DiscoveryStatus.initial) return;
    _load(forceRefresh: true);
  }

  final SearchNearbyServices _searchNearby;
  final GetServiceCategories _getCategories;

  DiscoveryStatus _status = DiscoveryStatus.initial;
  DiscoveryFilter _filter;
  List<ServiceListing> _listings = const [];
  List<ServiceCategory> _categories = const [];
  bool _isFallback = false;
  String? _errorMessage;
  String? _selectedListingId;
  int _requestId = 0;
  bool _disposed = false;

  DiscoveryStatus get status => _status;
  DiscoveryFilter get filter => _filter;
  List<ServiceListing> get listings => _listings;
  List<ServiceCategory> get categories => _categories;
  bool get isLoading => _status == DiscoveryStatus.loading;
  bool get isFallback => _isFallback;
  String? get errorMessage => _errorMessage;

  ServiceListing? get selectedListing {
    if (_selectedListingId == null) return null;
    for (final l in _listings) {
      if (l.id == _selectedListingId) return l;
    }
    return null;
  }

  /// Listing yang punya koordinat (dapat dipetakan).
  List<ServiceListing> get mappableListings =>
      _listings.where((l) => l.location != null).toList(growable: false);

  Future<void> init() async {
    if (_status != DiscoveryStatus.initial) return;
    await Future.wait([
      _getCategories()
          .then((cats) => _categories = cats)
          .catchError((_) => _categories = const []),
      _load(),
    ]);
  }

  Future<void> refresh({bool silent = false}) =>
      _load(silent: silent, forceRefresh: true);

  void setQuery(String query) {
    if (query == _filter.query) return;
    _applyFilter(_filter.copyWith(query: query));
  }

  void setCategory(String? categoryId) {
    if (categoryId == _filter.categoryId) return;
    _applyFilter(categoryId == null
        ? _filter.copyWith(clearCategory: true)
        : _filter.copyWith(categoryId: categoryId));
  }

  void setRadius(int meters) {
    if (meters == _filter.radiusMeters) return;
    _applyFilter(_filter.copyWith(radiusMeters: meters));
  }

  void setBarterOnly(bool value) {
    if (value == _filter.barterOnly) return;
    _applyFilter(_filter.copyWith(barterOnly: value));
  }

  void toggleBarterOnly() => setBarterOnly(!_filter.barterOnly);

  /// Chip "Jasa Tersedia" / "Kebutuhan Proyek" (null = semua jenis).
  void setKind(ListingKind? kind) {
    if (kind == _filter.kind) return;
    _applyFilter(kind == null
        ? _filter.copyWith(clearKind: true)
        : _filter.copyWith(kind: kind));
  }

  /// Chip "4.8+" di Beranda: aktifkan/matikan filter rating minimum.
  void toggleTopRated() => _applyFilter(
        _filter.minRating == null
            ? _filter.copyWith(minRating: AppConfig.topRatedThreshold)
            : _filter.copyWith(clearMinRating: true),
      );

  void selectListing(String? id) {
    if (id == _selectedListingId) return;
    _selectedListingId = id;
    _notify();
  }

  void _applyFilter(DiscoveryFilter next) {
    _filter = next;
    // Saring langsung dari cache jika tersedia sehingga tombol filter terasa 0ms.
    _load(silent: true, forceRefresh: false);
  }

  Future<void> _load({
    bool silent = false,
    bool forceRefresh = false,
  }) async {
    final requestId = ++_requestId;
    if (!(silent && (_status == DiscoveryStatus.success || _listings.isNotEmpty))) {
      _status = DiscoveryStatus.loading;
      _errorMessage = null;
      _notify();
    }

    try {
      final result =
          await _searchNearby(_filter, forceRefresh: forceRefresh);
      if (requestId != _requestId) return; // respons usang, abaikan
      final myId = AppConfig.useMockData
          ? null
          : AuthSession.instance.userId?.trim().toLowerCase();
      _listings = (myId != null && myId.isNotEmpty)
          ? result.listings
              .where((l) => l.providerId.trim().toLowerCase() != myId)
              .toList(growable: false)
          : result.listings;
      _isFallback = result.isFallback;
      _status = DiscoveryStatus.success;

      // Pertahankan pilihan marker bila masih ada di hasil; jika tidak,
      // pilih listing terdekat untuk kartu pratinjau di peta.
      final stillExists = _listings.any((l) => l.id == _selectedListingId);
      if (!stillExists) {
        _selectedListingId = _listings.isEmpty ? null : _listings.first.id;
      }
    } catch (error) {
      if (requestId != _requestId) return;
      _status = DiscoveryStatus.failure;
      _errorMessage = 'Gagal memuat layanan. Coba lagi sebentar.';
      debugPrint('[Discovery] $error');
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    catalogRevision.removeListener(_onCatalogChanged);
    super.dispose();
  }
}
