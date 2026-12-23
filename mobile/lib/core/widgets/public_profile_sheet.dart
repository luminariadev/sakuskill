import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../features/auth/data/auth_session.dart';
import '../../features/discovery/data/models/service_listing_model.dart';
import '../../features/discovery/domain/entities/service_listing.dart';
import '../config/app_config.dart';
import '../navigation/app_router.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import 'initials_avatar.dart';
import 'saku_sheets.dart';
import 'saku_surfaces.dart';

/// Menampilkan sheet profil publik pengguna lain (bio, foto, status akademik/umum,
/// keahlian ditawarkan & dicari, tautan portofolio, serta layanan aktifnya).
Future<void> showPublicProfileSheet(
  BuildContext context, {
  required String userId,
  required String fallbackName,
  String? fallbackMajor,
  ServiceListing? currentListing,
}) {
  return showSakuSheet<void>(
    context,
    builder: (_) => _PublicProfileSheetBody(
      userId: userId.trim(),
      fallbackName: fallbackName.trim().isEmpty ? 'Pengguna SakuSkill' : fallbackName.trim(),
      fallbackMajor: fallbackMajor?.trim(),
      currentListing: currentListing,
    ),
  );
}

class _PublicProfileSheetBody extends StatefulWidget {
  const _PublicProfileSheetBody({
    required this.userId,
    required this.fallbackName,
    this.fallbackMajor,
    this.currentListing,
  });

  final String userId;
  final String fallbackName;
  final String? fallbackMajor;
  final ServiceListing? currentListing;

  @override
  State<_PublicProfileSheetBody> createState() => _PublicProfileSheetBodyState();
}

class _PublicProfileSheetBodyState extends State<_PublicProfileSheetBody> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (AppConfig.useMockData || widget.userId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _profile = null;
      });
      return;
    }

    try {
      final token = AuthSession.instance.accessToken;
      final headers = <String, String>{'Accept': 'application/json'};
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      final res = await http
          .get(
            Uri.parse('${AppConfig.apiBaseUrl}/users/${widget.userId}'),
            headers: headers,
          )
          .timeout(AppConfig.networkTimeout);

      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
        setState(() {
          _profile = data is Map<String, dynamic> ? data : null;
          _loading = false;
          _error = null;
        });
      } else {
        setState(() {
          _loading = false;
          _error = 'Gagal memuat detail profil.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Koneksi bermasalah saat memuat profil.';
      });
    }
  }

  List<String> _stringList(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tautan portofolio disalin ke papan klip.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final name = (p?['nama'] ?? widget.fallbackName).toString().trim();
    final photo = (p?['foto_profil'] ?? p?['foto_url'])?.toString();
    final category = (p?['kategori_pengguna'] ?? 'Mahasiswa').toString();
    final major = (p?['jurusan'] ?? widget.fallbackMajor ?? '').toString().trim();
    final campus = (p?['asal_kampus'] ?? '').toString().trim();
    final verified = (p?['status_verifikasi'] ?? '') == 'Terverifikasi';
    final bio = (p?['deskripsi_profil'] ?? '').toString().trim();
    final portfolioUrl = (p?['tautan_portofolio'] ?? '').toString().trim();
    final rating = (p?['rata_rata_rating'] as num?)?.toDouble() ?? 0;
    final reviewCount = (p?['jumlah_ulasan'] as num?)?.toInt() ?? 0;

    final offered = <String>{
      ..._stringList(p?['keahlian_ditawarkan']),
      if (p?['keterampilan'] is List)
        for (final k in p!['keterampilan'] as List)
          if (k is Map && k['nama_keterampilan'] != null)
            k['nama_keterampilan'].toString().trim(),
    }.where((e) => e.isNotEmpty).toList();
    final wanted = _stringList(p?['keahlian_dicari']);
    final portfolioItems = p?['portofolio'] is List
        ? (p!['portofolio'] as List).whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];

    final activeListings = p?['layanan_aktif'] is List
        ? (p!['layanan_aktif'] as List)
            .whereType<Map<String, dynamic>>()
            .where((item) => item['listing_id']?.toString() != widget.currentListing?.id)
            .toList()
        : const <Map<String, dynamic>>[];

    final academicSummary = category == 'Umum'
        ? 'Pengguna Umum'
        : [
            'Mahasiswa',
            if (major.isNotEmpty) major,
            if (campus.isNotEmpty) campus,
          ].join(' · ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Row(
          children: [
            InitialsAvatar(name: name, photoUrl: photo, size: 58),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (verified) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.verified_rounded,
                          size: 17,
                          color: AppColors.primary,
                        ),
                      ],
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: const BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: AppRadius.pillBr,
                        ),
                        child: Text(
                          academicSummary,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryPressed,
                          ),
                        ),
                      ),
                      if (reviewCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: const BoxDecoration(
                            color: AppColors.warningSurface,
                            borderRadius: AppRadius.pillBr,
                          ),
                          child: Text(
                            '★ ${rating.toStringAsFixed(1)} ($reviewCount)',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.warningText,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        else if (_error != null)
          InfoBox(text: _error!, tone: SakuTone.warning)
        else ...[
          const Text(
            'Bio Singkat',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Text(
              bio.isNotEmpty ? bio : 'Pengguna belum menambahkan bio singkat.',
              style: TextStyle(
                fontSize: 12.5,
                height: 18 / 12.5,
                color: bio.isNotEmpty ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
          ),
          if (offered.isNotEmpty) ...[
            const Text(
              'Keahlian yang Ditawarkan',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in offered)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: AppRadius.pillBr,
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      skill,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryPressed,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (wanted.isNotEmpty) ...[
            const Text(
              'Keahlian yang Dicari / Diminati',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in wanted)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.barterSurface,
                      borderRadius: AppRadius.pillBr,
                      border: Border.all(
                        color: AppColors.barter.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      skill,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.barterText,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (portfolioUrl.isNotEmpty || portfolioItems.isNotEmpty) ...[
            const Text(
              'Portofolio',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            if (portfolioUrl.isNotEmpty)
              InkWell(
                onTap: () => _copyLink(portfolioUrl),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.escrowSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.escrow.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded, size: 17, color: AppColors.escrowText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          portfolioUrl,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.escrowText,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.copy_rounded, size: 15, color: AppColors.escrowText),
                    ],
                  ),
                ),
              ),
            for (final item in portfolioItems)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      (item['judul'] ?? 'Karya Portofolio').toString(),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if ((item['deskripsi'] ?? '').toString().trim().isNotEmpty)
                      Text(
                        item['deskripsi'].toString().trim(),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
          ],
          if (activeListings.isNotEmpty) ...[
            const Text(
              'Layanan Lainnya',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            for (final item in activeListings.take(3))
              InkWell(
                onTap: () {
                  final mapped = ServiceListingModel.fromJson({
                    ...item,
                    'penyedia_id': widget.userId,
                    'nama_penyedia': name,
                  });
                  Navigator.of(context).pop();
                  Navigator.of(context).pushNamed(
                    AppRoutes.serviceDetail,
                    arguments: mapped,
                  );
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              (item['judul'] ?? '').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              (item['tipe_penawaran'] ?? '').toString(),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }
}
