import 'package:flutter/widgets.dart';

import '../utils/geo.dart';

/// Konfigurasi runtime. Bisa diubah tanpa mengedit kode lewat --dart-define:
///
///   flutter run --dart-define=API_BASE_URL=https://sakuskill.vercel.app/api/v1
///   flutter run --dart-define=USE_MOCK_DATA=true
abstract final class AppConfig {
  static const String _apiOverride = String.fromEnvironment('API_BASE_URL');
  static String? customServerUrl;
  static bool? customUseMockData;

  /// Paksa memakai data contoh lokal (berguna untuk demo / saat backend mati / dalam widget test).
  static bool get useMockData {
    if (customUseMockData != null) return customUseMockData!;
    const fromEnv = bool.fromEnvironment('USE_MOCK_DATA');
    if (fromEnv) return true;
    final binding = WidgetsBinding.instance.runtimeType.toString();
    if (binding.contains('TestWidgetsFlutterBinding')) return true;
    return false;
  }

  /// Base URL sesuai docs/API_CONTRACT.md. Default mengarah ke backend HTTPS
  /// cloud di Vercel + Neon (`https://sakuskill-five.vercel.app/api/v1`, bisa
  /// di-override saat build atau runtime lewat `--dart-define=API_BASE_URL=...`)
  /// sehingga HP langsung terhubung dari jaringan mana pun secara real-time.
  static String get apiBaseUrl {
    if (customServerUrl != null && customServerUrl!.isNotEmpty) {
      return customServerUrl!;
    }
    if (_apiOverride.isNotEmpty) return _apiOverride;
    return 'https://sakuskill-five.vercel.app/api/v1';
  }

  /// Mengubah path media relatif (mis. `/users/<id>/avatar?v=...`) menjadi URL
  /// absolut terhadap [apiBaseUrl], sekaligus meneruskan `data:image/...` & HTTP/S.
  static String? resolveMediaUrl(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('data:image/') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('http://')) {
      return trimmed;
    }
    final base = apiBaseUrl.endsWith('/')
        ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
        : apiBaseUrl;
    return trimmed.startsWith('/') ? '$base$trimmed' : '$base/$trimmed';
  }

  static const Duration networkTimeout = Duration(seconds: 30);

  /// Titik pusat default: UIN Sunan Gunung Djati Kampus 1, Jl. A.H. Nasution,
  /// Cibiru, Bandung. Dipakai sebagai lokasi pengguna sampai modul lokasi
  /// perangkat (GPS) tersedia.
  static const GeoPoint campusCenter = GeoPoint(-6.93105, 107.71745);
  static const String campusLabel = 'Cibiru';

  /// Opsi radius (meter). Backend menerima radius_m >= 100.
  static const List<int> radiusOptions = [500, 1000, 2000, 3000];
  static const int defaultRadiusMeters = 2000;

  /// Ambang chip "4.8+" (rating penyedia) di Beranda.
  static const double topRatedThreshold = 4.8;

  /// Tile peta: OpenStreetMap standar (user agent diisi sesuai kebijakan
  /// tile OSM).
  ///
  /// Catatan: CARTO kini meminta API key (tile tampil "API KEY REQUIRED"),
  /// jadi default memakai tile OSM standar.
  static const String mapTileUrl = osmStandardTileUrl;
  static const List<String> mapTileSubdomains = <String>[];
  static const String mapAttribution = '© OpenStreetMap contributors';

  static const String osmStandardTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String osmUserAgent = 'id.ac.uinsgd.sakuskill';
}
