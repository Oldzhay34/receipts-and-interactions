import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../../recipe/recipe_routes.dart';
import '../../domain/entities/recommendation.dart';
import '../controllers/recommendation_controller.dart';
import 'recommendation_card.dart';

/// The result area under the search card. Which part is shown depends only on
/// the [RecommendationState] (exhaustive `switch` over the sealed class).
class ResultsSection extends ConsumerWidget {
  const ResultsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recommendationProvider);
    return switch (state) {
      RecommendationIdle() => const _Message(
          icon: Icons.restaurant_menu_rounded,
          text: 'Add what you have in the kitchen, then tap Find recipes.',
        ),
      RecommendationLoading() => const _Loading(),
      RecommendationError(:final message) => _ErrorView(
          message: message,
          onRetry: () => ref.read(recommendationProvider.notifier).search(),
        ),
      RecommendationEmpty(:final unknownIngredients) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (unknownIngredients.isNotEmpty)
              UnknownIngredientsWarning(ingredients: unknownIngredients),
            const _Message(
              icon: Icons.search_off_rounded,
              text: 'No recipes found. Try other ingredients or another '
                  'preparation time.',
            ),
          ],
        ),
      RecommendationLoaded(:final result) => _Results(result: result),
    };
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.result});

  final RecommendationResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (result.unknownIngredients.isNotEmpty)
          UnknownIngredientsWarning(ingredients: result.unknownIngredients),
        if (result.mode == RecommendationMode.coldStart)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Rate recipes you like and the list will be tailored to you.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        for (final recommendation in result.recommendations)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RecommendationCard(
              recommendation: recommendation,
              onTap: () => context.push(
                RecipeRoutes.location(recommendation.recipeId),
                extra: RecipeDetailArgs(
                  name: recommendation.name,
                  ownedIngredients: recommendation.matchedIngredients.toSet(),
                  userRating: recommendation.userRating,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "These ingredients were not recognised and were ignored."
class UnknownIngredientsWarning extends StatelessWidget {
  const UnknownIngredientsWarning({super.key, required this.ingredients});

  final List<String> ingredients;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = 'Not recognised and ignored: ${ingredients.join(', ')}.';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        container: true,
        label: 'Warning. $text',
        child: ExcludeSemantics(
          child: GlassCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.warning_amber_rounded,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Semantics(
          label: 'Loading recipes',
          liveRegion: true,
          child: const CupertinoActivityIndicator(radius: 14),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Semantics(
        liveRegion: true,
        child: Column(
          children: <Widget>[
            ExcludeSemantics(
              child: Icon(
                icon,
                size: 36,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          const SizedBox(height: 12),
          GlassButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            variant: GlassButtonVariant.secondary,
            expand: true,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
