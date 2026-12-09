import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../features/account/presentation/pages/account_page.dart';
import '../features/auth/domain/entities/app_user.dart';
import '../features/auth/presentation/controllers/auth_controller.dart';
import '../features/auth/presentation/pages/login_page.dart';
import '../features/auth/presentation/pages/register_page.dart';
import '../features/auth/presentation/pages/splash_page.dart';
import '../features/home/presentation/pages/home_page.dart';
import 'app_shell.dart';

/// `signedIn` of a session state: null while restoring.
bool? signedInOf(AsyncValue<AppUser?> auth) {
  if (auth.isLoading && !auth.hasValue) return null;
  return auth.valueOrNull != null;
}

final appRoutes = <RouteBase>[
  GoRoute(
    path: AppRoutes.splash,
    builder: (context, state) => const SplashPage(),
  ),
  GoRoute(
    path: AppRoutes.login,
    builder: (context, state) => const LoginPage(),
  ),
  GoRoute(
    path: AppRoutes.register,
    builder: (context, state) => const RegisterPage(),
  ),
  ShellRoute(
    builder: (context, state, child) =>
        AppShell(location: state.matchedLocation, child: child),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.home,
        pageBuilder: (context, state) =>
            NoTransitionPage<void>(key: state.pageKey, child: const HomePage()),
      ),
      GoRoute(
        path: AppRoutes.profile,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const AccountPage(),
        ),
      ),
    ],
  ),
];

/// The router, re-evaluating the auth guard whenever the session changes.
final routerProvider = Provider<GoRouter>((ref) {
  final session = ValueNotifier<bool?>(signedInOf(ref.read(authControllerProvider)));
  ref.listen<AsyncValue<AppUser?>>(
    authControllerProvider,
    (previous, next) => session.value = signedInOf(next),
  );
  final router = buildRouter(session: session, routes: appRoutes);
  ref.onDispose(() {
    router.dispose();
    session.dispose();
  });
  return router;
});
