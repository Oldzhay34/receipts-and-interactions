import '../entities/favorite_entry.dart';
import '../repositories/favorites_list_repository.dart';

class GetFavoritesPageUseCase {
  const GetFavoritesPageUseCase(this._repository);

  final FavoritesListRepository _repository;

  Future<FavoriteEntriesPage> call({required int offset, required int limit}) {
    if (offset < 0 || limit < 1) {
      throw ArgumentError('offset must be >= 0 and limit >= 1');
    }
    return _repository.page(offset: offset, limit: limit);
  }
}

class RemoveFavoriteUseCase {
  const RemoveFavoriteUseCase(this._repository);

  final FavoritesListRepository _repository;

  Future<void> call(int recipeId) => _repository.remove(recipeId);
}

/// Puts a favourite back (undo of a removal that failed).
class RestoreFavoriteUseCase {
  const RestoreFavoriteUseCase(this._repository);

  final FavoritesListRepository _repository;

  Future<void> call(int recipeId) => _repository.add(recipeId);
}
