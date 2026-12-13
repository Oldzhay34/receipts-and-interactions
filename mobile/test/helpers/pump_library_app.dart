import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/theme/app_theme.dart';
import 'package:food_recsys/features/favorites/favorites_providers.dart';
import 'package:food_recsys/features/history/history_providers.dart';
import 'package:food_recsys/features/recipe/recipe_routes.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_auth_repository.dart';
import 'fake_library_repositories.dart';
import 'container.dart';

/// What [pumpLibraryApp] built.
class LibraryHarness {
  LibraryHarness(this.router);

  final GoRouter router;

  /// The `extra` of the last push to the recipe route.
  RecipeDetailArgs? lastArgs;
}

/// Pumps [page] at `/` and a placeholder detail page at `/recipe/:id` on fake
/// history and favourites repositories. The viewport is tall unless [size]
/// says otherwise.
Future<LibraryHarness> pumpLibraryApp(
  WidgetTester tester, {
  required Widget page,
  FakeHistoryRepository? history,
  FakeFavoritesListRepository? favorites,
  Size size = const Size(800, 6000),
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  bool highContrast = false,
  EdgeInsets padding = EdgeInsets.zero,
  Widget Function(Widget page)? wrap,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late final LibraryHarness harness;
  final router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (context, state) =>
            wrap == null ? Scaffold(body: SafeArea(child: page)) : wrap(page),
      ),
      GoRoute(
        path: RecipeRoutes.pattern,
        builder: (context, state) {
          harness.lastArgs = state.extra as RecipeDetailArgs?;
          return Scaffold(
            body: Text('detail ${state.pathParameters['id']}'),
          );
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  harness = LibraryHarness(router);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        ...authOverrides(FakeAuthRepository(signedIn: testUser)),
        if (history != null)
          historyRepositoryProvider.overrideWithValue(history),
        if (favorites != null)
          favoritesListRepositoryProvider.overrideWithValue(favorites),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: brightness == Brightness.dark
            ? AppTheme.dark()
            : AppTheme.light(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
            highContrast: highContrast,
            padding: padding,
            viewPadding: padding,
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  return harness;
}
