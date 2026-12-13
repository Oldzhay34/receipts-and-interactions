import '../entities/favorite_entry.dart';

/// The signed-in user's favourites as a list. Failures are thrown as
/// `FavoritesFailure`.
abstract interface class FavoritesListRepository {
  /// Newest favourite first.
  Future<FavoriteEntriesPage> page({required int offset, required int limit});

  /// Idempotent: adding a favourite that exists is not an error.
  Future<void> add(int recipeId);

  /// Idempotent: removing a recipe that is not a favourite is not an error.
  Future<void> remove(int recipeId);
}
