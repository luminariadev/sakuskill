import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../utils/geo.dart';

/// Penyedia tile peta dengan cache memori + disk dan satu koneksi HTTP yang
/// dipakai ulang (keep-alive).
///
/// Mengapa: tile bawaan flutter_map mengunduh ulang setiap kali peta dibuka,
/// dan tiap tile membuka koneksi/TLS sendiri sehingga kanvas kosong beberapa
/// detik di jaringan seluler. Dengan cache + [prefetchCampus] yang dijalankan
/// saat aplikasi dibuka, tile area kampus sudah tersedia ketika tab Explore
/// dibuka, dan pembukaan berikutnya langsung dari disk.
class CachedTileProvider extends TileProvider {
  CachedTileProvider({super.headers});

  static final http.Client _client = http.Client();
  static final LinkedHashMap<String, Uint8List> _memory =
      LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _inflight =
      <String, Future<Uint8List?>>{};
  static const int _maxMemoryTiles = 400;
  static Directory? _dir;

  static Map<String, String> get _defaultHeaders =>
      <String, String>{'User-Agent': AppConfig.osmUserAgent};

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return _CachedTileImage(
      key: '${coordinates.z}_${coordinates.x}_${coordinates.y}',
      url: url,
      headers: <String, String>{..._defaultHeaders, ...headers},
    );
  }

  static Directory? _cacheDir() {
    if (kIsWeb) return null;
    final existing = _dir;
    if (existing != null) return existing;
    try {
      final dir = Directory('${Directory.systemTemp.path}/sakuskill_tiles');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return _dir = dir;
    } catch (_) {
      return null;
    }
  }

  /// Ambil tile dari memori → disk → jaringan. `null` bila gagal.
  static Future<Uint8List?> load(
    String key,
    String url,
    Map<String, String> headers,
  ) {
    final cached = _memory.remove(key);
    if (cached != null) {
      _memory[key] = cached; // jadikan paling baru dipakai (LRU)
      return Future<Uint8List?>.value(cached);
    }
    return _inflight[key] ??= _fetch(key, url, headers).whenComplete(() {
      _inflight.remove(key);
    });
  }

  static Future<Uint8List?> _fetch(
    String key,
    String url,
    Map<String, String> headers,
  ) async {
    final dir = _cacheDir();
    final file = dir == null ? null : File('${dir.path}/$key.png');
    try {
      if (file != null && file.existsSync()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return _remember(key, bytes);
      }
    } catch (_) {}
    try {
      final res = await _client
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final bytes = res.bodyBytes;
      if (file != null) {
        unawaited(
          file.writeAsBytes(bytes, flush: false).then((_) {}, onError: (_) {}),
        );
      }
      return _remember(key, bytes);
    } catch (_) {
      return null;
    }
  }

  static Uint8List _remember(String key, Uint8List bytes) {
    _memory[key] = bytes;
    while (_memory.length > _maxMemoryTiles) {
      _memory.remove(_memory.keys.first);
    }
    return bytes;
  }

  /// Unduh lebih awal tile di sekitar kampus untuk zoom yang dipakai radar
  /// Explore (radius 500 m–3 km), tanpa menunggu. Dipanggil saat aplikasi dibuka.
  static Future<void> prefetchCampus({
    GeoPoint center = AppConfig.campusCenter,
  }) async {
    if (AppConfig.useMockData || kIsWeb) return;
    // zoom → radius (m) yang perlu tercakup di zoom tersebut.
    const plan = <int, double>{13: 3600, 14: 2600, 15: 1300, 16: 700};
    final jobs = <_TileJob>[];
    plan.forEach((z, radius) {
      final dLat = radius / 111320;
      final dLng =
          radius / (111320 * math.cos(center.latitude * math.pi / 180));
      final x0 = _tileX(center.longitude - dLng, z);
      final x1 = _tileX(center.longitude + dLng, z);
      final y0 = _tileY(center.latitude + dLat, z);
      final y1 = _tileY(center.latitude - dLat, z);
      for (var x = x0; x <= x1; x++) {
        for (var y = y0; y <= y1; y++) {
          final url = AppConfig.mapTileUrl
              .replaceFirst('{z}', '$z')
              .replaceFirst('{x}', '$x')
              .replaceFirst('{y}', '$y');
          jobs.add(_TileJob('${z}_${x}_$y', url));
        }
      }
    });
    // Zoom paling dipakai (radius bawaan 2 km → z14) diunduh lebih dulu.
    jobs.sort((a, b) => _priority(a.key).compareTo(_priority(b.key)));
    const parallel = 4;
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length) {
        final job = jobs[next++];
        await load(job.key, job.url, _defaultHeaders);
      }
    }

    await Future.wait(List.generate(parallel, (_) => worker()));
  }

  static int _priority(String key) {
    final z = int.parse(key.split('_').first);
    return z == 14 ? 0 : (z == 15 ? 1 : (z == 13 ? 2 : 3));
  }

  static int _tileX(double lng, int z) =>
      ((lng + 180) / 360 * (1 << z)).floor();

  static int _tileY(double lat, int z) {
    final rad = lat * math.pi / 180;
    return ((1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) /
            2 *
            (1 << z))
        .floor();
  }

  @visibleForTesting
  static void clearMemory() => _memory.clear();
}

class _TileJob {
  const _TileJob(this.key, this.url);
  final String key;
  final String url;
}

class _CachedTileImage extends ImageProvider<_CachedTileImage> {
  const _CachedTileImage({
    required this.key,
    required this.url,
    required this.headers,
  });

  final String key;
  final String url;
  final Map<String, String> headers;

  @override
  Future<_CachedTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_CachedTileImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _CachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _decode(decode),
      scale: 1,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final bytes = await CachedTileProvider.load(key, url, headers);
    if (bytes == null) {
      throw NetworkImageLoadException(
        statusCode: 0,
        uri: Uri.parse(url),
      );
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _CachedTileImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
