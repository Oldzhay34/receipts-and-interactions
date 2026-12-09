import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../controllers/query_controller.dart';
import '../controllers/recommendation_controller.dart';
import '../widgets/ingredient_search_field.dart';
import '../widgets/minutes_filter.dart';
import '../widgets/results_section.dart';

/// Home tab: ingredient input, preparation-time filter and the recommended
/// recipes. Pull down to refresh the results. Only shows state; the work is
/// done by the notifiers.
class RecommendationPage extends ConsumerWidget {
  const RecommendationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final query = ref.watch(recommendationQueryProvider);
    final loading = ref.watch(recommendationProvider) is RecommendationLoading;
    return RefreshIndicator(
      onRefresh: () => ref.read(recommendationProvider.notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
        children: <Widget>[
          Semantics(
            header: true,
            child: Text('Recipes', style: theme.textTheme.headlineLarge),
          ),
          const SizedBox(height: 16),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('What do you have?', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                const IngredientSearchField(),
                const SizedBox(height: 16),
                Text('Preparation time', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                const MinutesFilter(),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GlassButton(
            label: 'Find recipes',
            icon: Icons.search_rounded,
            expand: true,
            loading: loading,
            onPressed: query.isEmpty || loading
                ? null
                : () => ref.read(recommendationProvider.notifier).search(),
          ),
          const SizedBox(height: 16),
          const ResultsSection(),
        ],
      ),
    );
  }
}
