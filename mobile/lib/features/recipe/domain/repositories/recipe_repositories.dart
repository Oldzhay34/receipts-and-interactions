import '../entities/recipe_detail.dart';

/// Reads recipes. Failures are thrown as `RecipeFailure`.
abstract interface class RecipeRepository {
  Future<RecipeDetail> getRecipe(int recipeId);
}

/// The signed-in user's ratings.
abstract interface class RatingsRepository {
  /// Sets the user's rating of a recipe (1..5); an existing one is replaced.
  Future<void> rate({required int recipeId, required int rating});

  /// The user's rating of [recipeId], or null if not rated.
  Future<int?> ratingOf(int recipeId);
}

/// The signed-in user's favourites.
abstract interface class FavoritesRepository {
  Future<bool> isFavorite(int recipeId);

  /// Idempotent: adding a favourite that exists is not an error.
  Future<void> add(int recipeId);

  /// Idempotent: removing a recipe that is not a favourite is not an error.
  Future<void> remove(int recipeId);
}
