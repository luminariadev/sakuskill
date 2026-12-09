import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/map/cached_tile_provider.dart';
import 'core/di/app_dependencies.dart';
import 'core/navigation/app_router.dart';
import 'core/storage/session_store.dart' as secure;
import 'features/auth/data/auth_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sessionStore = secure.SecureSessionStore();
  if (!AppConfig.useMockData) {
    await AuthSession.instance.restore(sessionStore);
  }
  final dependencies = AppDependencies.production(sessionStore: sessionStore)
    // Mulai bangunkan server sambil layar pertama tampil.
    ..warmUpServer();
  // Unduh tile peta kampus lebih awal agar tab Explore langsung terender.
  unawaited(CachedTileProvider.prefetchCampus());
  runApp(
    SakuSkillApp(
      dependencies: dependencies,
      initialRoute: AuthSession.instance.isLoggedIn
          ? AppRoutes.shell
          : AppRoutes.welcome,
    ),
  );
}
