import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/illustrations/empty_illustration.dart';
import '../../../../core/widgets/paged_list_view.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../recipe/recipe_routes.dart';
import '../../domain/entities/history_entry.dart';
import '../controllers/history_controller.dart';
import '../widgets/history_row.dart';

/// History tab: the recipes the user rated, newest first. Only shows state;
/// the paging is the controller's.
class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(historyProvider.notifier);
    return PagedListView<HistoryEntry>(
      title: 'History',
      loadingLabel: 'Loading your history',
      state: ref.watch(historyProvider),
      onRefresh: controller.refresh,
      onRetry: () => controller.reload(),
      onLoadMore: () => controller.loadMore(),
      empty: const EmptyState(
        kind: EmptyIllustrationKind.history,
        title: 'Nothing rated yet',
        message: 'Recipes you rate show up here, newest first.',
      ),
      itemBuilder: (context, entry) => HistoryRow(
        entry: entry,
        onOpen: () => _open(context, controller, entry),
      ),
    );
  }

  // The rating may change on the detail page, so the list reloads on return.
  Future<void> _open(
    BuildContext context,
    HistoryController controller,
    HistoryEntry entry,
  ) async {
    await context.push<void>(
      RecipeRoutes.location(entry.recipeId),
      extra: RecipeDetailArgs(
        name: entry.recipe?.name,
        userRating: entry.rating,
      ),
    );
    if (context.mounted) await controller.refresh();
  }
}
