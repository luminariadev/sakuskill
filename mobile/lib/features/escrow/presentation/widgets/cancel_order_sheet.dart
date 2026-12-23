import 'package:flutter/material.dart';

import '../../../../core/widgets/saku_buttons.dart';
import '../../../../core/widgets/saku_form.dart';
import '../../../../core/widgets/saku_sheets.dart';

/// Format sisa batas waktu bayar 24 jam agar mudah dibaca pengguna.
String formatPaymentCountdown(int? detikSisaBayar, DateTime? batasPembayaran) {
  int? secs = detikSisaBayar;
  if (secs == null && batasPembayaran != null) {
    secs = batasPembayaran.difference(DateTime.now()).inSeconds;
  }
  if (secs == null) return '24 jam';
  if (secs <= 0) return 'Waktu bayar habis';
  final hours = secs ~/ 3600;
  final minutes = (secs % 3600) ~/ 60;
  if (hours > 0) {
    return '$hours jam ${minutes.toString().padLeft(2, '0')} menit';
  }
  final safeMin = minutes < 1 ? 1 : minutes;
  return '$safeMin menit';
}

/// Bottom sheet konfirmasi & pemilihan alasan pembatalan pesanan sebelum dibayar.
Future<String?> showCancelOrderSheet(
  BuildContext context, {
  String? message,
}) {
  return showSakuSheet<String>(
    context,
    builder: (_) => _CancelOrderReasonSheet(message: message),
  );
}

class _CancelOrderReasonSheet extends StatefulWidget {
  const _CancelOrderReasonSheet({this.message});

  final String? message;

  @override
  State<_CancelOrderReasonSheet> createState() => _CancelOrderReasonSheetState();
}

class _CancelOrderReasonSheetState extends State<_CancelOrderReasonSheet> {
  int _reason = 0;
  final _noteController = TextEditingController();

  static const _reasons = [
    'Ingin mengubah spesifikasi atau jadwal pesanan',
    'Menemukan alternatif layanan lain',
    'Kebutuhan layanan dibatalkan',
    'Alasan lainnya...',
  ];

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SakuSheetContent(
      title: 'Batalkan Pesanan Ini?',
      message: widget.message ??
          'Karena pembayaran belum diverifikasi, pesanan dapat dibatalkan tanpa penalti. '
              'Pilih alasan pembatalan:',
      body: [
        RadioOptions(
          options: _reasons,
          selected: _reason,
          onChanged: (i) => setState(() => _reason = i),
        ),
        SakuTextField(
          controller: _noteController,
          label: 'Catatan tambahan (opsional)',
          hint: 'Tuliskan alasan singkat...',
          minLines: 2,
          maxLines: 4,
        ),
      ],
      confirmLabel: 'Konfirmasi Batalkan Pesanan',
      confirmVariant: SakuButtonVariant.destructive,
      cancelLabel: 'Kembali',
      onConfirm: () {
        final selectedReason = _reasons[_reason];
        final extra = _noteController.text.trim();
        final fullReason =
            extra.isNotEmpty ? '$selectedReason ($extra)' : selectedReason;
        Navigator.of(context).pop(fullReason);
      },
    );
  }
}
