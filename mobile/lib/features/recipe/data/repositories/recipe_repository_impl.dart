import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../domain/entities/recipe_detail.dart';
import '../../domain/entities/recipe_failure.dart';
import '../../domain/repositories/recipe_repositories.dart';
import '../datasources/recipe_api.dart';

/// Implements the three recipe repositories on [RecipeApi].
class RecipeRepositoryImpl
    implements RecipeRepository, RatingsRepository, FavoritesRepository {
  const RecipeRepositoryImpl(this._api);

  final RecipeApi _api;

  @override
  Future<RecipeDetail> getRecipe(int recipeId) =>
      _guard(() => _api.recipe(recipeId));

  @override
  Future<void> rate({required int recipeId, required int rating}) => _guard(
        () => _retryOnConflict(
          () => _api.rate(recipeId: recipeId, rating: rating),
        ),
      );

  @override
  Future<int?> ratingOf(int recipeId) => _guard(() async {
        var offset = 0;
        while (true) {
          final page = await _api.history(offset: offset);
          for (final item in page.items) {
            if (item.recipeId == recipeId) return item.rating;
          }
          offset += page.items.length;
          if (page.items.isEmpty || offset >= page.total) return null;
        }
      });

  @override
  Future<bool> isFavorite(int recipeId) => _guard(() async {
        var offset = 0;
        while (true) {
          final page = await _api.favorites(offset: offset);
          if (page.items.any((item) => item.recipeId == recipeId)) return true;
          offset += page.items.length;
          if (page.items.isEmpty || offset >= page.total) return false;
        }
      });

  @override
  Future<void> add(int recipeId) => _guard(
        () => _retryOnConflict(() => _api.addFavorite(recipeId)),
      );

  @override
  Future<void> remove(int recipeId) =>
      _guard(() => _api.removeFavorite(recipeId));

  /// 409 means "a concurrent duplicate write; retry" (api/openapi.json): one
  /// more attempt resolves it.
  Future<T> _retryOnConflict<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      if (error.response?.statusCode != 409) rethrow;
      return call();
    }
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      throw _failure(ApiException.fromDio(error));
    }
  }

  RecipeFailure _failure(ApiException error) {
    final status = error.statusCode;
    if (status == null) {
      return RecipeFailure(RecipeFailureKind.network, error.message);
    }
    return switch (status) {
      401 => const RecipeFailure(
          RecipeFailureKind.unauthorized,
          'Your session has ended. Please sign in again.',
        ),
      404 => const RecipeFailure(
          RecipeFailureKind.notFound,
          'This recipe is no longer available.',
        ),
      422 => RecipeFailure(RecipeFailureKind.invalidInput, error.message),
      503 => const RecipeFailure(
          RecipeFailureKind.unavailable,
          'Recipes are not available right now. Try again later.',
        ),
      _ => RecipeFailure(RecipeFailureKind.unknown, error.message),
    };
  }
}
