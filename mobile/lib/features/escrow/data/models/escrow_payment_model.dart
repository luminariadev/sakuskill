class EscrowPaymentModel {
  const EscrowPaymentModel({
    required this.paymentId,
    required this.orderId,
    required this.nominal,
    required this.statusKode,
    required this.statusPembayaran,
    required this.referensiSimulasi,
    required this.jumlahPercobaan,
    required this.bolehLanjutInProgress,
    required this.disclaimerKeterangan,
    this.metodeSimulasi = 'SIMULASI_MVP',
    this.midtransOrderId,
    this.midtransToken,
    this.midtransRedirectUrl,
    this.saldoDompetTerbaru,
  });

  final String paymentId;
  final String orderId;
  final double nominal;
  final String statusKode; // pending | success | failed
  final String statusPembayaran;
  final String referensiSimulasi;
  final int jumlahPercobaan;
  final bool bolehLanjutInProgress;
  final String disclaimerKeterangan;
  final String metodeSimulasi;
  final String? midtransOrderId;
  final String? midtransToken;
  final String? midtransRedirectUrl;
  final double? saldoDompetTerbaru;

  factory EscrowPaymentModel.fromJson(Map<String, dynamic> json) {
    // Parser nominal aman untuk string angka desimal dari backend PostgreSQL
    double parseNominal(dynamic val) {
      if (val == null) return 0.0;
      if (val is num) return val.toDouble();
      return double.tryParse(val.toString()) ?? 0.0;
    }

    final relasi = json['relasi_order'] as Map<String, dynamic>?;
    final disclaimer = json['disclaimer_mvp'] as Map<String, dynamic>?;
    final snap = json['snap'] as Map<String, dynamic>?;

    return EscrowPaymentModel(
      paymentId: json['payment_id']?.toString() ?? '',
      orderId: json['order_id']?.toString() ?? '',
      nominal: parseNominal(json['nominal']),
      statusKode: json['status_kode']?.toString() ?? 'pending',
      statusPembayaran: json['status_pembayaran']?.toString() ?? 'Menunggu',
      referensiSimulasi: json['referensi_simulasi']?.toString() ?? '',
      jumlahPercobaan: (json['jumlah_percobaan'] as num?)?.toInt() ?? 1,
      bolehLanjutInProgress: (relasi?['boleh_lanjut_in_progress'] as bool?) ??
          (json['status_kode'] == 'success'),
      disclaimerKeterangan: disclaimer?['keterangan']?.toString() ??
          'Simulasi pembayaran internal khusus MVP SakuSkill.',
      metodeSimulasi: json['metode_simulasi']?.toString() ?? 'SIMULASI_MVP',
      midtransOrderId: json['midtrans_order_id']?.toString() ??
          snap?['midtrans_order_id']?.toString(),
      midtransToken:
          json['midtrans_token']?.toString() ?? snap?['token']?.toString(),
      midtransRedirectUrl: json['midtrans_redirect_url']?.toString() ??
          snap?['redirect_url']?.toString(),
      saldoDompetTerbaru: json['saldo_dompet'] != null
          ? parseNominal(json['saldo_dompet'])
          : null,
    );
  }
}

class WalletMutationModel {
  const WalletMutationModel({
    required this.mutationId,
    required this.tipe,
    required this.nominal,
    required this.judul,
    required this.catatan,
    required this.referensi,
    this.dibuatPada,
  });

  final String mutationId;
  final String tipe;
  final int nominal;
  final String judul;
  final String catatan;
  final String referensi;
  final DateTime? dibuatPada;

  bool get isCredit => nominal >= 0;

  factory WalletMutationModel.fromJson(Map<String, dynamic> json) {
    final rawNominal = json['nominal'];
    final parsedNominal = rawNominal is num
        ? rawNominal.round()
        : (double.tryParse(rawNominal?.toString() ?? '0')?.round() ?? 0);
    return WalletMutationModel(
      mutationId: json['mutation_id']?.toString() ?? '',
      tipe: json['tipe']?.toString() ?? 'other',
      nominal: parsedNominal,
      judul: json['judul']?.toString() ?? 'Mutasi Dompet',
      catatan: json['catatan']?.toString() ?? '',
      referensi: json['referensi']?.toString() ?? '',
      dibuatPada: DateTime.tryParse(json['dibuat_pada']?.toString() ?? ''),
    );
  }
}

class WalletSummaryModel {
  const WalletSummaryModel({
    required this.saldoDompet,
    required this.mutations,
  });

  final int saldoDompet;
  final List<WalletMutationModel> mutations;

  factory WalletSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawSaldo = json['saldo_dompet'];
    final parsedSaldo = rawSaldo is num
        ? rawSaldo.round()
        : (double.tryParse(rawSaldo?.toString() ?? '0')?.round() ?? 0);
    final rawMut = json['mutations'] as List<dynamic>? ?? const [];
    return WalletSummaryModel(
      saldoDompet: parsedSaldo,
      mutations: rawMut
          .whereType<Map<String, dynamic>>()
          .map(WalletMutationModel.fromJson)
          .toList(growable: false),
    );
  }
}

class MidtransTopupSnapModel {
  const MidtransTopupSnapModel({
    required this.midtransOrderId,
    required this.nominal,
    required this.snapToken,
    required this.redirectUrl,
    required this.isSandbox,
  });

  final String midtransOrderId;
  final int nominal;
  final String snapToken;
  final String redirectUrl;
  final bool isSandbox;

  factory MidtransTopupSnapModel.fromJson(Map<String, dynamic> json) {
    final rawNominal = json['nominal'];
    return MidtransTopupSnapModel(
      midtransOrderId: json['midtrans_order_id']?.toString() ?? '',
      nominal: rawNominal is num
          ? rawNominal.round()
          : (double.tryParse(rawNominal?.toString() ?? '0')?.round() ?? 0),
      snapToken: json['snap_token']?.toString() ?? '',
      redirectUrl: json['redirect_url']?.toString() ?? '',
      isSandbox: json['is_sandbox'] as bool? ?? true,
    );
  }
}

class MidtransCheckResultModel {
  const MidtransCheckResultModel({
    required this.paid,
    required this.transactionStatus,
    required this.message,
    this.payment,
    this.saldoDompet,
  });

  final bool paid;
  final String transactionStatus;
  final String message;
  final EscrowPaymentModel? payment;
  final int? saldoDompet;
}