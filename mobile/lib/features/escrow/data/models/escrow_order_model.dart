import '../../../../core/config/app_config.dart';
import '../../../auth/data/auth_session.dart';

class OrderTimeExtensionModel {
  const OrderTimeExtensionModel({
    required this.extensionId,
    required this.pengajuId,
    required this.tambahanJam,
    required this.alasan,
    required this.statusPersetujuan,
  });

  final String extensionId;
  final String pengajuId;
  final int tambahanJam;
  final String alasan;
  final String statusPersetujuan; // pending | approved | rejected

  bool get isPending => statusPersetujuan == 'pending';
  bool get isApproved => statusPersetujuan == 'approved';
  bool get isRejected => statusPersetujuan == 'rejected';

  factory OrderTimeExtensionModel.fromJson(Map<String, dynamic> json) {
    return OrderTimeExtensionModel(
      extensionId: (json['extension_id'] ?? '') as String,
      pengajuId: (json['pengaju_id'] ?? '') as String,
      tambahanJam: ((json['tambahan_jam'] ?? 0) as num).toInt(),
      alasan: (json['alasan'] ?? '') as String,
      statusPersetujuan: (json['status_persetujuan'] ?? 'pending') as String,
    );
  }
}

class EscrowOrderModel {
  const EscrowOrderModel({
    required this.orderId,
    required this.kodePesanan,
    required this.judulLayanan,
    required this.statusPesanan,
    required this.statusEscrow,
    required this.harga,
    required this.stepperTahap,
    this.statusKode = 'requested',
    this.paymentStatusKode,
    this.bolehLanjutInProgress = false,
    this.sudahDiulas = false,
    this.listingId,
    this.pelangganId,
    this.penyediaId,
    this.labelStepper,
    this.namaLawanTransaksi,
    this.peranLawanTransaksi,
    this.lawanTerakhirAktif,
    this.fotoProfilLawanTransaksi,
    this.tenggat,
    this.detikTersisa,
    this.terlambatDetik = 0,
    this.isTerlambat = false,
    this.deskripsiBrief,
    this.catatanBrief,
    this.lampiranKlien,
    this.tautanBerkas,
    this.catatanPenyedia,
    this.mockupUrl,
    this.batasRevisi = 2,
    this.revisiTerpakai = 0,
    this.sisaRevisi = 2,
    this.catatanRevisiTerakhir,
    this.activeTimeExtension,
    this.unreadCount = 0,
    this.lastMessageText,
    this.lastMessageSenderId,
    this.lastMessageAt,
    this.isInquiry = false,
    this.batasPembayaran,
    this.detikSisaBayar,
  });

  final String orderId;
  final String kodePesanan;
  final String judulLayanan;
  final String statusPesanan;
  final String statusEscrow;
  final int harga;
  final int stepperTahap;
  final String statusKode;

  // Status Pembayaran Terpisah (Kontrak API v1.3)
  final String? paymentStatusKode; // pending | failed | success | null
  final bool bolehLanjutInProgress;
  final bool sudahDiulas;

  final String? listingId;
  final String? pelangganId;
  final String? penyediaId;
  final String? labelStepper;
  final String? namaLawanTransaksi;
  final String? peranLawanTransaksi;

  /// Kapan lawan transaksi terakhir memakai aplikasi (null = server belum
  /// mengirim; lihat docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md).
  final DateTime? lawanTerakhirAktif;

  /// "Online" bila lawan aktif dalam 2 menit terakhir.
  bool isLawanOnline([DateTime? now]) {
    final t = lawanTerakhirAktif;
    if (t == null) return false;
    return (now ?? DateTime.now()).difference(t).inSeconds.abs() <= 120;
  }
  final String? fotoProfilLawanTransaksi;
  final DateTime? tenggat;
  final int? detikTersisa;
  final int terlambatDetik;
  final bool isTerlambat;

  // Detail Brief & Kesepakatan
  final String? deskripsiBrief;
  final String? catatanBrief;
  final String? lampiranKlien;

  // Deliverable
  final String? tautanBerkas;
  final String? catatanPenyedia;
  final String? mockupUrl;

  // Kuota Revisi
  final int batasRevisi;
  final int revisiTerpakai;
  final int sisaRevisi;

  /// Catatan revisi terakhir dari pelanggan (null = belum pernah revisi).
  final String? catatanRevisiTerakhir;

  // Perpanjangan Waktu Aktif / Terbaru
  final OrderTimeExtensionModel? activeTimeExtension;

  // Ringkasan Chat & Unread Inbox
  final int unreadCount;
  final String? lastMessageText;
  final String? lastMessageSenderId;
  final DateTime? lastMessageAt;

  // Mode Diskusi Awal (Chat Penyedia) & Batas Waktu Bayar 24 Jam
  final bool isInquiry;
  final DateTime? batasPembayaran;
  final int? detikSisaBayar;

  bool get isPaymentExpired =>
      statusKode.toLowerCase() == 'accepted' &&
      batasPembayaran != null &&
      ((detikSisaBayar != null && detikSisaBayar! <= 0) ||
          batasPembayaran!.isBefore(DateTime.now()));

  /// Helper untuk menentukan peran pengguna saat ini pada transaksi ini.
  bool adalahPelanggan(String currentUserId) =>
      pelangganId != null &&
      pelangganId!.toLowerCase() == currentUserId.toLowerCase();

  bool adalahPenyedia(String currentUserId) =>
      penyediaId != null &&
      penyediaId!.toLowerCase() == currentUserId.toLowerCase();

  bool isCurrentUserProvider([String? userId]) {
    final uid = (userId ?? AuthSession.instance.userId ?? '').trim();
    if (uid.isNotEmpty) {
      if (penyediaId != null && penyediaId!.trim().isNotEmpty) {
        return penyediaId!.trim().toLowerCase() == uid.toLowerCase();
      }
      if (pelangganId != null && pelangganId!.trim().isNotEmpty) {
        return pelangganId!.trim().toLowerCase() != uid.toLowerCase();
      }
    }
    return (peranLawanTransaksi ?? '').toLowerCase().contains('pelanggan');
  }

  String opponentDisplayName([String? userId, String fallback = 'Mitra SakuSkill']) {
    final raw = (namaLawanTransaksi ?? '').trim();
    if (raw.isNotEmpty) return raw;
    return fallback;
  }

  String opponentRoleLabel([String? userId]) {
    final explicit = (peranLawanTransaksi ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    return isCurrentUserProvider(userId) ? 'Pelanggan' : 'Penyedia Jasa';
  }

  static int _parseMoney(dynamic raw) {
    if (raw is num) return raw.round();
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null) return parsed.round();
    }
    return 0;
  }

  static int _mapStepperTahap(String statusKode, dynamic rawTahap) {
    if (rawTahap is num) return rawTahap.toInt();
    switch (statusKode) {
      case 'requested':
      case 'negotiating':
        return 1;
      case 'accepted':
      case 'in_progress':
        return 2;
      case 'completion_requested':
        return 3;
      case 'completed':
      case 'rejected':
      case 'cancelled':
        return 4;
      default:
        return 1;
    }
  }

  static String _mapStatusEscrow(
    String statusKode,
    String? paymentKode,
    String? explicitEscrow,
  ) {
    if (explicitEscrow != null && explicitEscrow.isNotEmpty) {
      return explicitEscrow;
    }
    if (statusKode == 'completed') {
      return 'Dana Dilepas ke Penyedia (Simulasi)';
    }
    if (statusKode == 'rejected' || statusKode == 'cancelled') {
      return paymentKode == 'success'
          ? 'Dana Dikembalikan (Simulasi)'
          : 'Tidak Ada Dana Ditahan';
    }
    switch (paymentKode) {
      case 'success':
        return 'Dana Ditahan (Simulasi)';
      case 'pending':
        return 'Menunggu Pembayaran (Simulasi)';
      case 'failed':
        return 'Pembayaran Gagal (Simulasi)';
      default:
        return statusKode == 'accepted'
            ? 'Belum Dibayar'
            : 'Menunggu Kesepakatan';
    }
  }

  /// [currentUserId] menentukan siapa lawan transaksi bila backend tidak
  /// mengirim `lawan_transaksi` (daftar `GET /orders` hanya memberi
  /// `nama_pelanggan` & `nama_penyedia`). Default: pengguna sesi aktif.
  factory EscrowOrderModel.fromJson(
    Map<String, dynamic> json, {
    String? currentUserId,
  }) {
    final myId = (currentUserId ?? AuthSession.instance.userId)?.trim().toLowerCase();
    final iAmProvider = myId != null &&
        myId.isNotEmpty &&
        (json['penyedia_id'] as String?)?.trim().toLowerCase() == myId;
    final snapshotGig = json['snapshot_gig'] as Map<String, dynamic>?;
    final kesepakatan = json['kesepakatan'] as Map<String, dynamic>?;
    final lawan = json['lawan_transaksi'] as Map<String, dynamic>?;
    final payment =
        (json['payment'] ?? json['pembayaran']) as Map<String, dynamic>?;
    final relasiOrder = payment?['relasi_order'] as Map<String, dynamic>?;
    final reviews = json['reviews'] as List<dynamic>?;
    final brief = json['brief'] as Map<String, dynamic>?;
    final sla = json['sla'] as Map<String, dynamic>?;
    final deliverable = json['deliverable'] as Map<String, dynamic>?;
    final revisi = json['revisi'] as Map<String, dynamic>?;
    final rawExt = json['active_time_extension'] as Map<String, dynamic>?;

    final orderId = (json['order_id'] ?? '') as String;
    final statusKode = (json['status_kode'] ?? 'requested') as String;
    final paymentKode =
        (payment?['status_kode'] ?? json['payment_status_kode']) as String?;

    final rawTenggat = (kesepakatan?['deadline'] ??
        json['tenggat_pekerjaan'] ??
        sla?['tenggat'] ??
        json['tenggat']) as String?;
    final parsedTenggat =
        rawTenggat != null ? DateTime.tryParse(rawTenggat) : null;

    final paymentDeadline = json['payment_deadline'] as Map<String, dynamic>?;
    final rawPayDue =
        (paymentDeadline?['batas_pembayaran'] ?? json['batas_pembayaran'])
            ?.toString();
    final parsedPayDue =
        rawPayDue != null ? DateTime.tryParse(rawPayDue) : null;

    final now = DateTime.now();
    final isTerminal = const {
      'completed',
      'rejected',
      'cancelled',
    }.contains(statusKode);

    final computedLate = (sla?['is_terlambat'] as bool?) ??
        (parsedTenggat != null && !isTerminal && parsedTenggat.isBefore(now));
    final computedRemaining = (sla?['detik_tersisa'] as num?)?.toInt() ??
        parsedTenggat?.difference(now).inSeconds.clamp(0, 31536000);
    final computedLateSeconds =
        (parsedTenggat != null && !isTerminal && parsedTenggat.isBefore(now))
            ? now.difference(parsedTenggat).inSeconds
            : 0;

    final shortCode = orderId.length >= 8
        ? 'ORD-${orderId.substring(0, 8).toUpperCase()}'
        : orderId;

    final scopeText = (kesepakatan?['scope'] ??
        json['ruang_lingkup'] ??
        json['catatan_kebutuhan'] ??
        brief?['deskripsi']) as String?;

    final maxRev = ((revisi?['batas_maksimal'] ?? 2) as num).toInt();
    final usedRev = ((revisi?['telah_digunakan'] ?? 0) as num).toInt();
    final remRev = ((revisi?['sisa_kesempatan'] ?? (maxRev - usedRev)) as num)
        .toInt()
        .clamp(0, maxRev);

    final pelangganId = (json['pelanggan_id'] as String?)?.trim();
    final penyediaId = (json['penyedia_id'] as String?)?.trim();
    final sessionUid = myId;
    final viewerIsProvider = sessionUid != null &&
        sessionUid.isNotEmpty &&
        penyediaId != null &&
        penyediaId.toLowerCase() == sessionUid;
    final viewerIsCustomer = sessionUid != null &&
        sessionUid.isNotEmpty &&
        pelangganId != null &&
        pelangganId.toLowerCase() == sessionUid;

    final rawNamaPelanggan = (json['nama_pelanggan'] as String?)?.trim();
    final rawNamaPenyedia = (json['nama_penyedia'] as String?)?.trim();
    final resolvedOpponentName = (lawan?['nama'] as String?)?.trim().isNotEmpty == true
        ? (lawan!['nama'] as String).trim()
        : viewerIsProvider
            ? (rawNamaPelanggan ?? rawNamaPenyedia)
            : viewerIsCustomer
                ? (rawNamaPenyedia ?? rawNamaPelanggan)
                : (rawNamaPenyedia ?? rawNamaPelanggan);
    final resolvedOpponentRole = (lawan?['peran'] as String?)?.trim().isNotEmpty == true
        ? (lawan!['peran'] as String).trim()
        : viewerIsProvider
            ? 'Pelanggan'
            : (rawNamaPenyedia != null ? 'Penyedia Jasa' : null);
    final rawFotoPelanggan = json['foto_profil_pelanggan']?.toString();
    final rawFotoPenyedia = json['foto_profil_penyedia']?.toString();
    final resolvedOpponentPhoto = AppConfig.resolveMediaUrl(
      lawan?['foto_profil']?.toString() ??
          (viewerIsProvider
              ? (rawFotoPelanggan ?? rawFotoPenyedia)
              : (rawFotoPenyedia ?? rawFotoPelanggan)),
    );

    return EscrowOrderModel(
      orderId: orderId,
      kodePesanan: (json['kode_pesanan'] ?? shortCode) as String,
      judulLayanan: (snapshotGig?['judul'] ??
              json['snapshot_judul'] ??
              json['judul_layanan'] ??
              scopeText ??
              'Pesanan Layanan') as String,
      statusPesanan: (json['status_pesanan'] ?? 'Diajukan') as String,
      statusEscrow: _mapStatusEscrow(
        statusKode,
        paymentKode,
        (json['status_escrow'] ?? payment?['status_dana_simulasi']) as String?,
      ),
      harga: _parseMoney(
        kesepakatan?['harga_final'] ??
            json['harga_kesepakatan'] ??
            snapshotGig?['harga_awal'] ??
            json['snapshot_harga'] ??
            json['harga'] ??
            json['harga_disepakati'],
      ),
      stepperTahap: _mapStepperTahap(statusKode, json['stepper_tahap']),
      statusKode: statusKode,
      paymentStatusKode: paymentKode,
      bolehLanjutInProgress:
          (relasiOrder?['boleh_lanjut_in_progress'] as bool?) ??
              (json['boleh_lanjut_in_progress'] as bool?) ??
              (paymentKode == 'success'),
      sudahDiulas:
          (json['sudah_diulas'] as bool?) ?? (reviews?.isNotEmpty ?? false),
      listingId: (json['gig_id'] ?? json['listing_id']) as String?,
      pelangganId: pelangganId,
      penyediaId: penyediaId,
      labelStepper:
          (json['label_stepper'] ?? json['status_pesanan']) as String?,
      namaLawanTransaksi: resolvedOpponentName,
      peranLawanTransaksi: resolvedOpponentRole,
      lawanTerakhirAktif: DateTime.tryParse(
        ((iAmProvider
                    ? json['terakhir_aktif_pelanggan']
                    : json['terakhir_aktif_penyedia']) ??
                lawan?['terakhir_aktif'] ??
                '')
            .toString(),
      )?.toLocal(),
      fotoProfilLawanTransaksi: resolvedOpponentPhoto,
      tenggat: parsedTenggat,
      detikTersisa: computedRemaining,
      terlambatDetik: computedLateSeconds,
      isTerlambat: computedLate,
      deskripsiBrief: scopeText,
      catatanBrief: (json['catatan_kebutuhan'] ??
          snapshotGig?['ketentuan'] ??
          json['snapshot_ketentuan'] ??
          brief?['catatan']) as String?,
      lampiranKlien: brief?['lampiran_klien'] as String?,
      tautanBerkas:
          (deliverable?['tautan_berkas'] ?? json['tautan_berkas']) as String?,
      catatanPenyedia: (deliverable?['catatan_penyedia'] ??
          json['catatan_penyedia']) as String?,
      mockupUrl:
          (deliverable?['mockup_url'] ?? json['mockup_url']) as String?,
      batasRevisi: maxRev,
      revisiTerpakai: usedRev,
      sisaRevisi: remRev,
      catatanRevisiTerakhir: (revisi?['catatan_terakhir'] as String?)?.trim(),
      activeTimeExtension:
          rawExt != null ? OrderTimeExtensionModel.fromJson(rawExt) : null,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessageText:
          (json['pesan_terakhir'] as Map<String, dynamic>?)?['isi_pesan']
              as String?,
      lastMessageSenderId:
          (json['pesan_terakhir'] as Map<String, dynamic>?)?['sender_id']
              as String?,
      lastMessageAt: DateTime.tryParse(
        ((json['pesan_terakhir'] as Map<String, dynamic>?)?['dibuat_pada'] ??
                    json['diubah_pada'] ??
                    json['dibuat_pada'])
                ?.toString() ??
            '',
      ),
      isInquiry: (json['is_inquiry'] as bool?) ?? false,
      batasPembayaran: parsedPayDue,
      detikSisaBayar: (paymentDeadline?['detik_tersisa'] as num?)?.toInt() ??
          parsedPayDue?.difference(now).inSeconds.clamp(0, 86400),
    );
  }

  EscrowOrderModel copyWith({
    String? orderId,
    String? kodePesanan,
    String? judulLayanan,
    String? statusPesanan,
    String? statusEscrow,
    int? harga,
    int? stepperTahap,
    String? statusKode,
    String? paymentStatusKode,
    bool? bolehLanjutInProgress,
    bool? sudahDiulas,
    String? listingId,
    String? pelangganId,
    String? penyediaId,
    String? labelStepper,
    String? namaLawanTransaksi,
    String? peranLawanTransaksi,
    DateTime? lawanTerakhirAktif,
    String? fotoProfilLawanTransaksi,
    DateTime? tenggat,
    int? detikTersisa,
    int? terlambatDetik,
    bool? isTerlambat,
    String? deskripsiBrief,
    String? catatanBrief,
    String? lampiranKlien,
    String? tautanBerkas,
    String? catatanPenyedia,
    String? mockupUrl,
    int? batasRevisi,
    int? revisiTerpakai,
    int? sisaRevisi,
    String? catatanRevisiTerakhir,
    OrderTimeExtensionModel? activeTimeExtension,
    int? unreadCount,
    String? lastMessageText,
    String? lastMessageSenderId,
    DateTime? lastMessageAt,
    bool? isInquiry,
    DateTime? batasPembayaran,
    int? detikSisaBayar,
  }) {
    return EscrowOrderModel(
      orderId: orderId ?? this.orderId,
      kodePesanan: kodePesanan ?? this.kodePesanan,
      judulLayanan: judulLayanan ?? this.judulLayanan,
      statusPesanan: statusPesanan ?? this.statusPesanan,
      statusEscrow: statusEscrow ?? this.statusEscrow,
      harga: harga ?? this.harga,
      stepperTahap: stepperTahap ?? this.stepperTahap,
      statusKode: statusKode ?? this.statusKode,
      paymentStatusKode: paymentStatusKode ?? this.paymentStatusKode,
      bolehLanjutInProgress:
          bolehLanjutInProgress ?? this.bolehLanjutInProgress,
      sudahDiulas: sudahDiulas ?? this.sudahDiulas,
      listingId: listingId ?? this.listingId,
      pelangganId: pelangganId ?? this.pelangganId,
      penyediaId: penyediaId ?? this.penyediaId,
      labelStepper: labelStepper ?? this.labelStepper,
      namaLawanTransaksi: namaLawanTransaksi ?? this.namaLawanTransaksi,
      peranLawanTransaksi: peranLawanTransaksi ?? this.peranLawanTransaksi,
      lawanTerakhirAktif: lawanTerakhirAktif ?? this.lawanTerakhirAktif,
      fotoProfilLawanTransaksi:
          fotoProfilLawanTransaksi ?? this.fotoProfilLawanTransaksi,
      tenggat: tenggat ?? this.tenggat,
      detikTersisa: detikTersisa ?? this.detikTersisa,
      terlambatDetik: terlambatDetik ?? this.terlambatDetik,
      isTerlambat: isTerlambat ?? this.isTerlambat,
      deskripsiBrief: deskripsiBrief ?? this.deskripsiBrief,
      catatanBrief: catatanBrief ?? this.catatanBrief,
      lampiranKlien: lampiranKlien ?? this.lampiranKlien,
      tautanBerkas: tautanBerkas ?? this.tautanBerkas,
      catatanPenyedia: catatanPenyedia ?? this.catatanPenyedia,
      mockupUrl: mockupUrl ?? this.mockupUrl,
      batasRevisi: batasRevisi ?? this.batasRevisi,
      revisiTerpakai: revisiTerpakai ?? this.revisiTerpakai,
      sisaRevisi: sisaRevisi ?? this.sisaRevisi,
      catatanRevisiTerakhir: catatanRevisiTerakhir ?? this.catatanRevisiTerakhir,
      activeTimeExtension: activeTimeExtension ?? this.activeTimeExtension,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessageText: lastMessageText ?? this.lastMessageText,
      lastMessageSenderId: lastMessageSenderId ?? this.lastMessageSenderId,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      isInquiry: isInquiry ?? this.isInquiry,
      batasPembayaran: batasPembayaran ?? this.batasPembayaran,
      detikSisaBayar: detikSisaBayar ?? this.detikSisaBayar,
    );
  }
}