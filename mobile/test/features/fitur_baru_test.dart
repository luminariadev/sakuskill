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
}
