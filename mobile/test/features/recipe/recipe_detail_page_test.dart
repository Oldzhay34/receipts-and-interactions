// Widget tests of the recipe screen: content, highlight of the user's own
// ingredients, rating, favourite (with rollback), states, accessibility.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';
import 'package:food_recsys/features/recipe/domain/entities/recipe_detail.dart';
import 'package:food_recsys/features/recipe/domain/entities/recipe_failure.dart';
import 'package:food_recsys/features/recipe/recipe_routes.dart';

import '../../helpers/fake_recipe_repository.dart';
import '../../helpers/fake_recommendation_repository.dart';
import '../../helpers/pump_reco_app.dart';

const _args = RecipeDetailArgs(
  name: 'Garlic lemon chicken',
  ownedIngredients: <String>{'chicken', 'Garlic'},
);

Future<void> _open(
  WidgetTester tester,
  FakeRecipeRepository recipes, {
  double textScale = 1.0,
  RecipeDetailArgs? args = _args,
}) async {
  // Tall screen: the ListView builds every section, not only the visible ones.
  tester.view.physicalSize = const Size(800, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpRecoApp(
    tester,
    recommendations: FakeRecommendationRepository(),
    recipes: recipes,
    textScale: textScale,
    initialLocation: RecipeRoutes.location(11),
    detailArgs: args,
  );
  await settle(tester);
}

void main() {
  testWidgets('shows name, time, rating, ingredients, steps and nutrition',
      (tester) async {
    await _open(tester, FakeRecipeRepository());

    expect(find.text('Garlic lemon chicken'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('4.5 (120 ratings)'), findsOneWidget);
    expect(find.text('Bright and simple.'), findsOneWidget);
    expect(find.text('Ingredients (4)'), findsOneWidget);
    expect(find.text('Steps (2)'), findsOneWidget);
    expect(find.text('Season the chicken.'), findsOneWidget);
    expect(find.text('Roast for 40 minutes.'), findsOneWidget);
    expect(find.text('Nutrition'), findsOneWidget);
    expect(find.text('Calories'), findsOneWidget);
    expect(find.text('310.5'), findsOneWidget);
    expect(find.text('Total fat (% daily value)'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    // A nutrient the API has no number for is not shown.
    expect(find.text('Sugar (% daily value)'), findsNothing);
  });

  testWidgets('the user\'s own ingredients are marked (any letter case)',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, FakeRecipeRepository());

    expect(find.text('You have 2 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('chicken, you have this'), findsOneWidget);
    expect(find.bySemanticsLabel('garlic, you have this'), findsOneWidget);
    expect(find.bySemanticsLabel('lemon'), findsOneWidget);
    expect(find.bySemanticsLabel('thyme'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('"potato" matches the recipe\'s "potatos" and "chopped onions"',
      (tester) async {
    final handle = tester.ensureSemantics();
    final recipes = FakeRecipeRepository(
      recipe: const RecipeDetail(
        recipeId: 11,
        name: 'Hash',
        nRatings: 0,
        ingredients: <String>['potatos', 'chopped onions', 'butter'],
        steps: <String>['Fry.'],
      ),
    );
    await _open(
      tester,
      recipes,
      args: const RecipeDetailArgs(
        name: 'Hash',
        ownedIngredients: <String>{'potato', 'onion'},
      ),
    );

    expect(find.text('You have 2 of 3'), findsOneWidget);
    expect(find.bySemanticsLabel('potatos, you have this'), findsOneWidget);
    expect(
      find.bySemanticsLabel('chopped onions, you have this'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('butter'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('without a list (deep link) nothing is marked', (tester) async {
    await _open(tester, FakeRecipeRepository(), args: null);
    expect(find.textContaining('You have'), findsNothing);
    expect(find.text('Ingredients (4)'), findsOneWidget);
  });

  testWidgets('loading state first', (tester) async {
    final handle = tester.ensureSemantics();
    final gate = Completer<void>();
    // The recipe request does not answer until the gate opens.
    await pumpRecoApp(
      tester,
      recommendations: FakeRecommendationRepository(),
      recipes: _SlowRecipes(gate.future),
      initialLocation: RecipeRoutes.location(11),
      detailArgs: _args,
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Loading recipe'), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('error state offers "Try again"', (tester) async {
    final recipes = FakeRecipeRepository()..getError = recipeNetworkFailure;
    await _open(tester, recipes);
    expect(find.text('Could not reach the server.'), findsOneWidget);

    recipes.getError = null;
    await tester.tap(find.widgetWithText(GlassButton, 'Try again'));
    await settle(tester);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
  });

  testWidgets('a missing recipe has no retry button', (tester) async {
    final recipes = FakeRecipeRepository()
      ..getError = const RecipeFailure(
        RecipeFailureKind.notFound,
        'This recipe is no longer available.',
      );
    await _open(tester, recipes);
    expect(find.text('This recipe is no longer available.'), findsOneWidget);
    expect(find.widgetWithText(GlassButton, 'Try again'), findsNothing);
  });

  testWidgets('rating: a tap on 4 stars saves 4', (tester) async {
    final handle = tester.ensureSemantics();
    final recipes = FakeRecipeRepository();
    await _open(tester, recipes);
    expect(find.text('Not rated yet'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Rate 4 out of 5 stars'));
    await settle(tester);

    expect(recipes.rated, <int>[4]);
    expect(find.text('You rated 4 out of 5'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('rating that fails goes back and shows the message',
      (tester) async {
    final handle = tester.ensureSemantics();
    final recipes = FakeRecipeRepository(userRating: 2)
      ..rateError = recipeNetworkFailure;
    await _open(tester, recipes);
    expect(find.text('You rated 2 out of 5'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Rate 5 out of 5 stars'));
    await settle(tester);

    expect(find.text('You rated 2 out of 5'), findsOneWidget);
    expect(find.text('Could not reach the server.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('favourite: the button changes at once and stays on success',
      (tester) async {
    final gate = Completer<void>();
    final recipes = FakeRecipeRepository()..gate = gate.future;
    await _open(tester, recipes);
    expect(find.text('Add to favourites'), findsOneWidget);

    await tester.tap(find.widgetWithText(GlassButton, 'Add to favourites'));
    await tester.pump();
    // Optimistic: already switched, the server has not answered yet.
    expect(find.text('Remove from favourites'), findsOneWidget);

    gate.complete();
    await settle(tester);
    expect(find.text('Remove from favourites'), findsOneWidget);
    expect(recipes.favorite, isTrue);
  });

  testWidgets('favourite that fails rolls back and tells the user',
      (tester) async {
    final recipes = FakeRecipeRepository()..favoriteError = recipeNetworkFailure;
    await _open(tester, recipes);

    await tester.tap(find.widgetWithText(GlassButton, 'Add to favourites'));
    await settle(tester);

    expect(find.text('Add to favourites'), findsOneWidget);
    expect(find.text('Remove from favourites'), findsNothing);
    expect(find.text('Could not reach the server.'), findsOneWidget);
    expect(recipes.favorite, isFalse);
  });

  testWidgets('a recipe that is already a favourite starts as one',
      (tester) async {
    await _open(tester, FakeRecipeRepository(favorite: true));
    expect(find.text('Remove from favourites'), findsOneWidget);
  });

  group('accessibility', () {
    testWidgets('five star buttons with labels and 44 pt targets',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, FakeRecipeRepository(userRating: 3));

      for (var star = 1; star <= 5; star++) {
        final finder = find.bySemanticsLabel('Rate $star out of 5 stars');
        expect(finder, findsOneWidget);
        final size = tester.getSize(finder);
        expect(size.width, greaterThanOrEqualTo(GlassAccessibility.minTapTarget));
        expect(size.height, greaterThanOrEqualTo(GlassAccessibility.minTapTarget));
      }
      expect(find.byTooltip('Back'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('no overflow at 3x text size (Dynamic Type)', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _open(tester, FakeRecipeRepository(), textScale: 3);

      expect(tester.takeException(), isNull);
      expect(find.text('Garlic lemon chicken'), findsOneWidget);
    });
  });
}

/// A repository whose recipe request waits for [recipeGate].
class _SlowRecipes extends FakeRecipeRepository {
  _SlowRecipes(this.recipeGate);

  final Future<void> recipeGate;

  @override
  Future<RecipeDetail> getRecipe(int recipeId) async {
    await recipeGate;
    return super.getRecipe(recipeId);
  }
}
