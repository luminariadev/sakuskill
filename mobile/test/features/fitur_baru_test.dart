import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuskill/app.dart';
import 'package:sakuskill/core/di/app_dependencies.dart';
import 'package:sakuskill/core/navigation/app_router.dart';

void main() {
  testWidgets('Chat pesanan: kolom ketik menempel di bawah, tidak memenuhi layar',
      (tester) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SakuSkillApp(
      dependencies: AppDependencies.offline(),
      initialRoute: AppRoutes.orderChat,
    ));
    await tester.pumpAndSettle();

    final input = tester.getRect(find.byKey(const Key('chat-input')));
    expect(input.height, lessThan(80));
    expect(input.bottom, greaterThan(860 - 90)); // di dasar layar
  });

  testWidgets('Tab Chat: tanpa tombol refresh & tanpa label sinkronisasi',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SakuSkillApp(
      dependencies: AppDependencies.offline(),
      initialRoute: AppRoutes.shell,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-chat')));
    await tester.pumpAndSettle();

    expect(find.text('Pesan & Diskusi'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.textContaining('Sinkronisasi'), findsNothing);
    // Beranda tetap terpasang di belakang tab, jadi cek milik tab Chat saja.
    expect(
      find.ancestor(
        of: find.text('Pesan & Diskusi'),
        matching: find.byType(RefreshIndicator),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Sheet Isi Saldo: tombol tidak tertutup tombol navigasi HP',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    // Tombol navigasi Android (edge-to-edge) setinggi 120 px.
    tester.view.viewPadding = const FakeViewPadding(bottom: 120);
    tester.view.padding = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SakuSkillApp(
      dependencies: AppDependencies.offline(),
      initialRoute: AppRoutes.wallet,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Isi Saldo').first);
    await tester.pumpAndSettle();

    final button = find.textContaining('Lanjut ke Pembayaran');
    expect(button, findsOneWidget);
    expect(tester.getRect(button).bottom, lessThanOrEqualTo(2400 - 120));
  });
}
