import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/theme/app_theme.dart';
import 'package:food_recsys/features/recipe/presentation/pages/recipe_detail_page.dart';
import 'package:food_recsys/features/recipe/recipe_providers.dart';
import 'package:food_recsys/features/recipe/recipe_routes.dart';
import 'package:food_recsys/features/recommendation/presentation/controllers/ingredient_search_controller.dart';
import 'package:food_recsys/features/recommendation/presentation/pages/recommendation_page.dart';
import 'package:food_recsys/features/recommendation/recommendation_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'container.dart';
import 'fake_auth_repository.dart';
import 'fake_recipe_repository.dart';
import 'fake_recommendation_repository.dart';

/// Pumps the recommendation page (route `/`) and the recipe detail page
/// (route `/recipe/:id`) on fake repositories.
Future<void> pumpRecoApp(
  WidgetTester tester, {
  required FakeRecommendationRepository recommendations,
  FakeRecipeRepository? recipes,
  double textScale = 1.0,
  String initialLocation = '/',
  RecipeDetailArgs? detailArgs,
}) async {
  final recipeRepository = recipes ?? FakeRecipeRepository();
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(
          body: SafeArea(child: RecommendationPage()),
        ),
      ),
      GoRoute(
        path: RecipeRoutes.pattern,
        builder: (context, state) => RecipeDetailPage(
          recipeId: int.parse(state.pathParameters['id']!),
          args: state.extra is RecipeDetailArgs
              ? state.extra! as RecipeDetailArgs
              : detailArgs,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        ...authOverrides(FakeAuthRepository(signedIn: testUser)),
        recommendationRepositoryProvider.overrideWithValue(recommendations),
        recipeRepositoryProvider.overrideWithValue(recipeRepository),
        ratingsRepositoryProvider.overrideWithValue(recipeRepository),
        favoritesRepositoryProvider.overrideWithValue(recipeRepository),
        ingredientSearchDebounceProvider.overrideWithValue(
          const Duration(milliseconds: 5),
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Lets timers and async work finish without waiting for endless animations
/// (a loading spinner never "settles").
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}
