import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/paging/paged_controller.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/entities/favorite_entry.dart';
import '../../domain/entities/favorites_failure.dart';
import '../../favorites_providers.dart';

/// The favourites, a page at a time. Reloads every time the tab opens and
/// when another user signs in.
final favoritesProvider = NotifierProvider.autoDispose<FavoritesController,
    PagedState<FavoriteEntry>>(FavoritesController.new);

class FavoritesController extends PagedController<FavoriteEntry> {
  @override
  PagedState<FavoriteEntry> build() {
    // Another user's favourites are never shown to the next user.
    ref.watch(authControllerProvider.select((auth) => auth.valueOrNull?.id));
    return super.build();
  }

  @override
  Future<({List<FavoriteEntry> items, int total})> fetchPage(
    int offset,
    int limit,
  ) async {
    final page = await ref.read(getFavoritesPageUseCaseProvider)(
      offset: offset,
      limit: limit,
    );
    return (items: page.entries, total: page.total);
  }

  @override
  Object keyOf(FavoriteEntry item) => item.recipeId;

  @override
  String messageFor(Object error) => error is FavoritesFailure
      ? error.message
      : 'Something went wrong. Please try again.';

  /// Removes a favourite. The row disappears at once; when the server
  /// refuses, the row comes back and the result is false.
  Future<bool> remove(int recipeId) async {
    final removed = removeLocally((entry) => entry.recipeId == recipeId);
    if (removed == null) return true;
    try {
      await ref.read(removeFavoriteUseCaseProvider)(recipeId);
      return true;
    } on Object {
      restoreLocally(removed);
      return false;
    }
  }
}
