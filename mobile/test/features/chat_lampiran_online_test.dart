import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuskill/app.dart';
import 'package:sakuskill/core/di/app_dependencies.dart';
import 'package:sakuskill/core/navigation/app_router.dart';
import 'package:sakuskill/core/widgets/saku_transaction.dart';
import 'package:sakuskill/features/escrow/data/models/escrow_order_model.dart';

// PNG 1x1 transparan.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  group('ChatAttachment', () {
    test('data URI bolak-balik, MIME dari ekstensi, label ukuran', () {
      final a = ChatAttachment.fromBytes(
          name: 'foto.png', mime: 'image/png', bytes: _png);
      expect(a.dataUri, startsWith('data:image/png;base64,'));
      expect(a.bytes, _png);
      expect(a.isImage, isTrue);
      final back = ChatAttachment.fromJson(a.toJson())!;
      expect(back.name, 'foto.png');
      expect(back.size, _png.length);
      expect(ChatAttachment.mimeFor('Laporan.PDF'), 'application/pdf');
      expect(ChatAttachment.mimeFor('virus.exe'), isNull);
      expect(
        const ChatAttachment(name: 'x', mime: 'application/pdf', size: 1250000)
            .sizeLabel,
        '1,3 MB',
      );
      expect(ChatAttachment.fromJson(null), isNull);
    });
  });

  group('Status online lawan', () {
    const base = {
      'order_id': 'o1',
      'pelanggan_id': 'c1',
      'penyedia_id': 'p1',
      'nama_pelanggan': 'Citra',
      'nama_penyedia': 'Budi',
      'status_kode': 'accepted',
    };

    test('penyedia memakai terakhir_aktif_pelanggan; ≤ 2 menit = online', () {
      final now = DateTime.now();
      final o = EscrowOrderModel.fromJson({
        ...base,
        'terakhir_aktif_pelanggan':
            now.subtract(const Duration(seconds: 30)).toUtc().toIso8601String(),
        'terakhir_aktif_penyedia':
            now.subtract(const Duration(hours: 3)).toUtc().toIso8601String(),
      }, currentUserId: 'p1');
      expect(o.isLawanOnline(now), isTrue);

      final asCustomer = EscrowOrderModel.fromJson({
        ...base,
        'terakhir_aktif_pelanggan': now.toUtc().toIso8601String(),
        'terakhir_aktif_penyedia':
            now.subtract(const Duration(hours: 3)).toUtc().toIso8601String(),
      }, currentUserId: 'c1');
      expect(asCustomer.isLawanOnline(now), isFalse);
    });

    test('server lama (tanpa field) → tidak pernah online', () {
      final o = EscrowOrderModel.fromJson(base, currentUserId: 'p1');
      expect(o.lawanTerakhirAktif, isNull);
      expect(o.isLawanOnline(), isFalse);
    });
  });

  testWidgets('Gelembung menampilkan foto dan kartu dokumen', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          ChatBubble(
            message: ChatMessage(
              text: 'contoh',
              time: '10:00',
              mine: true,
              attachment: ChatAttachment.fromBytes(
                  name: 'a.png', mime: 'image/png', bytes: _png),
            ),
          ),
          const ChatBubble(
            message: ChatMessage(
              text: '',
              time: '10:01',
              attachment: ChatAttachment(
                  name: 'brief.pdf', mime: 'application/pdf', size: 245000),
            ),
          ),
        ]),
      ),
    ));
    expect(find.byKey(const Key('chat-attachment-image')), findsOneWidget);
    expect(find.byKey(const Key('chat-attachment-file')), findsOneWidget);
    expect(find.text('brief.pdf'), findsOneWidget);
    expect(find.text('245 KB'), findsOneWidget);
  });

  testWidgets('Chat pesanan punya tombol lampiran & menu pilihannya',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SakuSkillApp(
      dependencies: AppDependencies.offline(),
      initialRoute: AppRoutes.orderChat,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-attach')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('attach-gallery')), findsOneWidget);
    expect(find.byKey(const Key('attach-camera')), findsOneWidget);
    expect(find.byKey(const Key('attach-file')), findsOneWidget);
    // Server tidak kirim status → tidak ada label Online palsu.
    expect(find.byKey(const Key('chat-online')), findsNothing);
  });
}
