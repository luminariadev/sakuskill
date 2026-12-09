import 'package:flutter/material.dart';

import 'app.dart';
import 'core/config/app_config.dart';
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
  runApp(
    SakuSkillApp(
      dependencies: dependencies,
      initialRoute: AuthSession.instance.isLoggedIn
          ? AppRoutes.shell
          : AppRoutes.welcome,
    ),
  );
}
