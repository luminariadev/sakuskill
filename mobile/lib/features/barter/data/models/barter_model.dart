import '../../../../core/config/app_config.dart';

class BarterAgreementModel {
  const BarterAgreementModel({
    required this.id,
    required this.listingId,
    this.listingPengajuId,
    required this.pengajuId,
    required this.penerimaId,
    required this.deskripsiJasaPengaju,
    required this.deskripsiJasaPenerima,
    required this.tenggatPekerjaan,
    this.setujuPengaju = false,
    this.setujuPenerima = false,
    this.konfirmasiSelesaiPengaju = false,
    this.konfirmasiSelesaiPenerima = false,
    required this.status,
    required this.statusKode,
    required this.namaPengaju,
    required this.namaPenerima,
    this.fotoProfilPengaju,
    this.fotoProfilPenerima,
    this.tautanBerkasPengaju,
    this.tautanBerkasPenerima,
    this.catatanKonfirmasiPengaju,
    this.catatanKonfirmasiPenerima,
    this.sudahDiulas = false,
    this.ratingSaya,
    this.unreadCount = 0,
    this.lastMessageText,
    this.lastMessageSenderId,
    this.lastMessageAt,
  });

  factory BarterAgreementModel.fromJson(Map<String, dynamic> json) {
    final lastMsg = json['pesan_terakhir'] as Map<String, dynamic>?;
    return BarterAgreementModel(
      id: (json['barter_id'] ?? json['id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      listingPengajuId: json['listing_pengaju_id']?.toString(),
      pengajuId: (json['pengaju_id'] ?? '').toString(),
      penerimaId: (json['penerima_id'] ?? '').toString(),
      deskripsiJasaPengaju: (json['deskripsi_jasa_pengaju'] ?? '').toString(),
      deskripsiJasaPenerima: (json['deskripsi_jasa_penerima'] ?? '').toString(),
      tenggatPekerjaan: json['tenggat_pekerjaan'] != null
          ? DateTime.tryParse(json['tenggat_pekerjaan'].toString()) ?? DateTime.now()
          : DateTime.now(),
      setujuPengaju: json['setuju_pengaju'] == true,
      setujuPenerima: json['setuju_penerima'] == true,
      konfirmasiSelesaiPengaju: json['konfirmasi_selesai_pengaju'] == true,
      konfirmasiSelesaiPenerima: json['konfirmasi_selesai_penerima'] == true,
      status: (json['status'] ?? 'Diajukan').toString(),
      statusKode: (json['status_kode'] ?? 'requested').toString(),
      namaPengaju: (json['nama_pengaju'] ?? '').toString(),
      namaPenerima: (json['nama_penerima'] ?? '').toString(),
      fotoProfilPengaju:
          AppConfig.resolveMediaUrl(json['foto_profil_pengaju']?.toString()),
      fotoProfilPenerima:
          AppConfig.resolveMediaUrl(json['foto_profil_penerima']?.toString()),
      tautanBerkasPengaju: json['tautan_berkas_pengaju']?.toString(),
      tautanBerkasPenerima: json['tautan_berkas_penerima']?.toString(),
      catatanKonfirmasiPengaju: json['catatan_konfirmasi_pengaju']?.toString(),
      catatanKonfirmasiPenerima: json['catatan_konfirmasi_penerima']?.toString(),
      sudahDiulas: json['sudah_diulas'] == true,
      ratingSaya: (json['rating_saya'] as num?)?.toInt(),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessageText: lastMsg?['isi_pesan']?.toString(),
      lastMessageSenderId: lastMsg?['sender_id']?.toString(),
      lastMessageAt: DateTime.tryParse(
        (lastMsg?['dibuat_pada'] ?? json['diubah_pada'] ?? json['dibuat_pada'])
                ?.toString() ??
            '',
      ),
    );
  }

  final String id;
  final String listingId;
  final String? listingPengajuId;
  final String pengajuId;
  final String penerimaId;
  final String deskripsiJasaPengaju;
  final String deskripsiJasaPenerima;
  final DateTime tenggatPekerjaan;
  final bool setujuPengaju;
  final bool setujuPenerima;
  final bool konfirmasiSelesaiPengaju;
  final bool konfirmasiSelesaiPenerima;
  final String status;
  final String statusKode;
  final String namaPengaju;
  final String namaPenerima;
  final String? fotoProfilPengaju;
  final String? fotoProfilPenerima;
  final String? tautanBerkasPengaju;
  final String? tautanBerkasPenerima;
  final String? catatanKonfirmasiPengaju;
  final String? catatanKonfirmasiPenerima;
  final bool sudahDiulas;
  final int? ratingSaya;
  final int unreadCount;
  final String? lastMessageText;
  final String? lastMessageSenderId;
  final DateTime? lastMessageAt;

  String? partnerAvatarUrl(String? currentUserId) {
    final me = (currentUserId ?? '').trim().toLowerCase();
    return me == pengajuId.trim().toLowerCase()
        ? fotoProfilPenerima
        : fotoProfilPengaju;
  }

  bool get isCompleted => statusKode == 'completed' || status == 'Selesai';
  bool get isInProgress => statusKode == 'in_progress' || status == 'Dikerjakan';
  bool get isWaitingConfirmation =>
      statusKode == 'completion_requested' || status == 'Menunggu Konfirmasi';
}
