import 'dart:async';

import 'package:food_recsys/features/recipe/domain/entities/recipe_detail.dart';
import 'package:food_recsys/features/recipe/domain/entities/recipe_failure.dart';
import 'package:food_recsys/features/recipe/domain/repositories/recipe_repositories.dart';

const sampleRecipe = RecipeDetail(
  recipeId: 11,
  name: 'Garlic lemon chicken',
  minutes: 45,
  minutesBin: 'medium',
  avgRating: 4.5,
  nRatings: 120,
  description: 'Bright and simple.',
  ingredients: <String>['chicken', 'garlic', 'lemon', 'thyme'],
  steps: <String>['Season the chicken.', 'Roast for 40 minutes.'],
  tags: <String>['dinner'],
  nutrition: <String, double?>{
    'calories': 310.5,
    'total_fat_pdv': 12,
    'sugar_pdv': null,
  },
);

const recipeNetworkFailure = RecipeFailure(
  RecipeFailureKind.network,
  'Could not reach the server.',
);

/// In-memory recipe, rating and favourite repositories for tests.
class FakeRecipeRepository
    implements RecipeRepository, RatingsRepository, FavoritesRepository {
  FakeRecipeRepository({
    this.recipe = sampleRecipe,
    this.favorite = false,
    this.userRating,
  });

  RecipeDetail recipe;
  bool favorite;
  int? userRating;

  /// Thrown by [getRecipe] when set.
  Object? getError;

  /// Thrown by [isFavorite] / [ratingOf] when set (the user's own state).
  Object? libraryError;

  /// Thrown by [add] / [remove] when set.
  Object? favoriteError;

  /// Thrown by [rate] when set.
  Object? rateError;

  /// When set, [add] / [remove] / [rate] wait for it.
  Future<void>? gate;

  int addCalls = 0;
  int removeCalls = 0;
  final List<int> rated = <int>[];

  @override
  Future<RecipeDetail> getRecipe(int recipeId) async {
    if (getError != null) throw getError!;
    return recipe;
  }

  @override
  Future<bool> isFavorite(int recipeId) async {
    if (libraryError != null) throw libraryError!;
    return favorite;
  }

  @override
  Future<int?> ratingOf(int recipeId) async {
    if (libraryError != null) throw libraryError!;
    return userRating;
  }

  @override
  Future<void> add(int recipeId) async {
    addCalls++;
    await gate;
    if (favoriteError != null) throw favoriteError!;
    favorite = true;
  }

  @override
  Future<void> remove(int recipeId) async {
    removeCalls++;
    await gate;
    if (favoriteError != null) throw favoriteError!;
    favorite = false;
  }

  @override
  Future<void> rate({required int recipeId, required int rating}) async {
    rated.add(rating);
    await gate;
    if (rateError != null) throw rateError!;
    userRating = rating;
  }
}
