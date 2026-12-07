import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sakuskill/core/di/app_dependencies.dart';
import 'package:sakuskill/core/navigation/app_router.dart';
import 'package:sakuskill/core/network/api_client.dart';
import 'package:sakuskill/core/network/api_exception.dart';
import 'package:sakuskill/core/storage/session_store.dart';
import 'package:sakuskill/features/auth/data/auth_repository.dart';
import 'package:sakuskill/features/auth/presentation/pages/verify_email_page.dart';

http.Response _json(Object body, int status) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  late InMemorySessionStore session;
  late List<http.Request> requests;

  ApiAuthRepository repoFor(MockClientHandler handler) {
    requests = [];
    session = InMemorySessionStore();
    final api = ApiClient(
      client: MockClient((req) {
        requests.add(req);
        return handler(req);
      }),
      baseUrl: 'http://localhost:3000/api/v1',
      tokenProvider: session.token,
      releaseMode: false,
    );
    return ApiAuthRepository(api, session);
  }

  group('Kontrak verifikasi email', () {
    test('daftar tanpa token → EmailVerificationRequired, sesi kosong', () async {
      final repo = repoFor((_) async => _json({
            'success': true,
            'data': {
              'perlu_verifikasi_email': true,
              'email': 'budi@kampus.ac.id',
              'kirim_ulang_dalam_detik': 45,
            },
          }, 201));
      await expectLater(
        repo.register(name: 'Budi', email: 'budi@kampus.ac.id', password: 'Rahasia123'),
        throwsA(isA<EmailVerificationRequired>()
            .having((e) => e.email, 'email', 'budi@kampus.ac.id')
            .having((e) => e.resendAfterSeconds, 'jeda', 45)),
      );
      expect(session.isLoggedIn, isFalse);
    });

    test('verifikasi kode → POST /auth/email/verify & sesi tersimpan', () async {
      final repo = repoFor((_) async => _json({
            'success': true,
            'data': {
              'user': {
                'user_id': 'u1',
                'nama': 'Budi',
                'email': 'budi@kampus.ac.id',
                'status_verifikasi': 'Belum Terverifikasi',
              },
              'token': 'tok-baru',
            },
          }, 200));
      final s = await repo.verifyEmail(email: ' budi@kampus.ac.id ', code: '123456');
      expect(s.token, 'tok-baru');
      expect(session.isLoggedIn, isTrue);
      expect(requests.single.url.path, '/api/v1/auth/email/verify');
      expect(jsonDecode(requests.single.body),
          {'email': 'budi@kampus.ac.id', 'kode': '123456'});
    });

    test('kirim ulang → jeda dari server; 429 dilempar', () async {
      var call = 0;
      final repo = repoFor((_) async => ++call == 1
          ? _json({'success': true, 'data': {'kirim_ulang_dalam_detik': 60}}, 200)
          : _json({
              'success': false,
              'error': {'code': 'TERLALU_CEPAT', 'message': 'Tunggu sebentar'},
            }, 429));
      expect(await repo.resendEmailCode(email: 'b@x.id'), 60);
      await expectLater(
        repo.resendEmailCode(email: 'b@x.id'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 429)),
      );
    });

    test('login 403 EMAIL_NOT_VERIFIED diteruskan sebagai ApiException', () async {
      final repo = repoFor((_) async => _json({
            'success': false,
            'error': {
              'code': EmailVerificationRequired.loginErrorCode,
              'message': 'Email belum diverifikasi.',
            },
          }, 403));
      await expectLater(
        repo.login(email: 'b@x.id', password: 'Rahasia123'),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'EMAIL_NOT_VERIFIED')),
      );
    });

    test('server lama (ada token) → daftar langsung berhasil', () async {
      final repo = repoFor((_) async => _json({
            'success': true,
            'data': {
              'user': {'user_id': 'u1', 'nama': 'Budi', 'email': 'b@x.id'},
              'token': 'tok',
            },
          }, 201));
      final s = await repo.register(name: 'Budi', email: 'b@x.id', password: 'Rahasia123');
      expect(s.token, 'tok');
    });
  });

  group('Layar Verifikasi Email', () {
    late AppDependencies deps;
    late List<String?> pushed;

    Future<void> pump(WidgetTester tester, {bool fromRegister = true}) async {
      deps = AppDependencies.offline();
      pushed = [];
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppScope(
        dependencies: deps,
        child: MaterialApp(
          initialRoute: '/uji',
          // Rute tujuan dicatat saja; isinya diuji di tes lain.
          onGenerateRoute: (settings) {
            if (settings.name == '/uji') {
              return MaterialPageRoute(
                builder: (_) => VerifyEmailPage(
                  args: VerifyEmailArgs(
                    email: 'budi@kampus.ac.id',
                    fromRegister: fromRegister,
                    resendAfterSeconds: 3,
                  ),
                ),
              );
            }
            pushed.add(settings.name);
            return MaterialPageRoute(builder: (_) => const SizedBox());
          },
        ),
      ));
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('kode salah tampil di field, hitung mundur kirim ulang',
        (tester) async {
      await pump(tester);
      expect(find.text('Verifikasi Email'), findsOneWidget);
      expect(find.textContaining('budi@kampus.ac.id'), findsOneWidget);
      expect(find.text('Kirim ulang kode dalam 3 detik'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('verify-code')), '111111');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Kode salah. Periksa lagi email Anda.'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Kirim ulang kode'), findsOneWidget);
    });

    testWidgets('kode benar (demo 123456) dari Login → Beranda', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pump(tester, fromRegister: false);
      // '/' pertama dibuat Navigator sendiri karena initialRoute '/uji'.
      pushed.clear();
      await tester.enterText(
          find.byKey(const Key('verify-code')), DemoAuthRepository.demoCode);
      await tester.pumpAndSettle();
      expect(deps.session.isLoggedIn, isTrue);
      expect(pushed, [AppRoutes.shell]);
      expect(find.byType(VerifyEmailPage), findsNothing);
    });
  });
}
