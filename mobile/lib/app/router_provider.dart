import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/router/glass_page.dart';
import '../features/account/presentation/pages/account_page.dart';
import '../features/auth/domain/entities/app_user.dart';
import '../features/auth/presentation/controllers/auth_controller.dart';
import '../features/auth/presentation/pages/login_page.dart';
import '../features/auth/presentation/pages/register_page.dart';
import '../features/auth/presentation/pages/splash_page.dart';
import '../features/favorites/presentation/pages/favorites_page.dart';
import '../features/history/presentation/pages/history_page.dart';
import '../features/recipe/presentation/pages/recipe_detail_page.dart';
import '../features/recipe/recipe_routes.dart';
import '../features/recommendation/presentation/pages/recommendation_page.dart';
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
  // Full screen above the tab bar; `extra` carries what the list already knows.
  GoRoute(
    path: RecipeRoutes.pattern,
    pageBuilder: (context, state) => glassPage<void>(
      key: state.pageKey,
      slide: true,
      child: RecipeDetailPage(
        recipeId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
        args: state.extra is RecipeDetailArgs
            ? state.extra! as RecipeDetailArgs
            : null,
      ),
    ),
  ),
  ShellRoute(
    builder: (context, state, child) =>
        AppShell(location: state.matchedLocation, child: child),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.home,
        pageBuilder: (context, state) => glassPage<void>(
          key: state.pageKey,
          child: const RecommendationPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.favorites,
        pageBuilder: (context, state) => glassPage<void>(
          key: state.pageKey,
          child: const FavoritesPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.history,
        pageBuilder: (context, state) => glassPage<void>(
          key: state.pageKey,
          child: const HistoryPage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profile,
        pageBuilder: (context, state) => glassPage<void>(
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
