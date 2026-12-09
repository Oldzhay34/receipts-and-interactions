import '../entities/recipe_detail.dart';
import '../entities/recipe_failure.dart';
import '../repositories/recipe_repositories.dart';

class GetRecipeUseCase {
  const GetRecipeUseCase(this._repository);

  final RecipeRepository _repository;

  Future<RecipeDetail> call(int recipeId) => _repository.getRecipe(recipeId);
}

/// Rates a recipe. Stars outside 1..5 never reach the server.
class RateRecipeUseCase {
  const RateRecipeUseCase(this._repository);

  static const minStars = 1;
  static const maxStars = 5;

  final RatingsRepository _repository;

  Future<void> call({required int recipeId, required int rating}) {
    if (rating < minStars || rating > maxStars) {
      throw const RecipeFailure(
        RecipeFailureKind.invalidInput,
        'Choose 1 to 5 stars.',
      );
    }
    return _repository.rate(recipeId: recipeId, rating: rating);
  }
}

class FindUserRatingUseCase {
  const FindUserRatingUseCase(this._repository);

  final RatingsRepository _repository;

  Future<int?> call(int recipeId) => _repository.ratingOf(recipeId);
}

class IsFavoriteUseCase {
  const IsFavoriteUseCase(this._repository);

  final FavoritesRepository _repository;

  Future<bool> call(int recipeId) => _repository.isFavorite(recipeId);
}

/// Adds or removes a favourite.
class SetFavoriteUseCase {
  const SetFavoriteUseCase(this._repository);

  final FavoritesRepository _repository;

  Future<void> call({required int recipeId, required bool favorite}) =>
      favorite ? _repository.add(recipeId) : _repository.remove(recipeId);
}
