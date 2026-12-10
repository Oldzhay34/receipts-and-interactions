import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/feedback/haptics.dart';
import '../../../../core/widgets/illustrations/empty_illustration.dart';
import '../../../../core/widgets/paged_list_view.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../recipe/recipe_routes.dart';
import '../../domain/entities/favorite_entry.dart';
import '../controllers/favorites_controller.dart';
import '../widgets/favorite_row.dart';

/// Favourites tab: the recipes the user saved, newest first. Only shows
/// state; paging and removal are the controller's.
class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(favoritesProvider.notifier);
    return PagedListView<FavoriteEntry>(
      title: 'Favorites',
      loadingLabel: 'Loading your favorites',
      state: ref.watch(favoritesProvider),
      onRefresh: controller.refresh,
      onRetry: () => controller.reload(),
      onLoadMore: () => controller.loadMore(),
      empty: const EmptyState(
        kind: EmptyIllustrationKind.favorites,
        title: 'No favorites yet',
        message: 'Tap the heart on a recipe to keep it here.',
      ),
      itemBuilder: (context, entry) => FavoriteRow(
        entry: entry,
        onOpen: () => _open(context, controller, entry),
        onRemove: () => _remove(context, controller, entry),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    FavoritesController controller,
    FavoriteEntry entry,
  ) async {
    await context.push<void>(
      RecipeRoutes.location(entry.recipeId),
      extra: RecipeDetailArgs(name: entry.recipe?.name),
    );
    // The heart on the detail page may have been switched off.
    if (context.mounted) await controller.refresh();
  }

  Future<void> _remove(
    BuildContext context,
    FavoritesController controller,
    FavoriteEntry entry,
  ) async {
    Haptics.light();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await controller.remove(entry.recipeId);
    if (ok) {
      Haptics.success();
      return;
    }
    Haptics.error();
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Could not remove the favorite. It was put back.'),
      ),
    );
  }
}
