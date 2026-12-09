import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/widgets/glass/glass.dart';
import '../../recipe_routes.dart';
import '../controllers/recipe_detail_controller.dart';
import '../formatters.dart';
import '../widgets/recipe_sections.dart';
import '../widgets/star_rating.dart';

/// Recipe detail: ingredients (the ones the user has highlighted), steps,
/// nutrition, rating and favourite. Only shows state; changes go through
/// [RecipeDetailController].
class RecipeDetailPage extends ConsumerWidget {
  const RecipeDetailPage({super.key, required this.recipeId, this.args});

  final int recipeId;
  final RecipeDetailArgs? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = RecipeDetailRequest(
      recipeId,
      knownUserRating: args?.userRating,
    );
    final state = ref.watch(recipeDetailProvider(request));
    final controller = ref.read(recipeDetailProvider(request).notifier);
    final theme = Theme.of(context);
    return Scaffold(
      body: GlassBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go(AppRoutes.home),
                  ),
                ),
              ),
              Expanded(
                child: switch (state) {
                  RecipeDetailLoading() => Center(
                      child: Semantics(
                        label: 'Loading recipe',
                        liveRegion: true,
                        child: const CupertinoActivityIndicator(radius: 14),
                      ),
                    ),
                  RecipeDetailFailed(:final message, :final canRetry) =>
                    _FailedView(
                      message: message,
                      onRetry: canRetry ? controller.load : null,
                    ),
                  RecipeDetailLoaded loaded => _LoadedView(
                      state: loaded,
                      owned: args?.ownedIngredients ?? const <String>{},
                      controller: controller,
                      theme: theme,
                    ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FailedView extends StatelessWidget {
  const _FailedView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        if (onRetry != null) ...<Widget>[
          const SizedBox(height: 16),
          GlassButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            variant: GlassButtonVariant.secondary,
            expand: true,
            onPressed: onRetry,
          ),
        ],
      ],
    );
  }
}

class _LoadedView extends StatelessWidget {
  const _LoadedView({
    required this.state,
    required this.owned,
    required this.controller,
    required this.theme,
  });

  final RecipeDetailLoaded state;
  final Set<String> owned;
  final RecipeDetailController controller;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final recipe = state.recipe;
    final avg = recipe.avgRating;
    final description = recipe.description;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(recipe.name, style: theme.textTheme.headlineMedium),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: <Widget>[
            _Meta(
              icon: Icons.schedule_rounded,
              text: formatMinutes(recipe.minutes),
            ),
            if (avg != null)
              _Meta(
                icon: Icons.star_rounded,
                text: '${formatRating(avg)} (${recipe.nRatings} ratings)',
              ),
          ],
        ),
        if (description != null && description.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(description.trim(), style: theme.textTheme.bodyLarge),
        ],
        const SizedBox(height: 16),
        if (state.message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                state.message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Semantics(
                header: true,
                child: Text('Your rating', style: theme.textTheme.titleMedium),
              ),
              const SizedBox(height: 4),
              StarRating(
                value: state.userRating,
                enabled: !state.ratingBusy,
                onChanged: controller.rate,
              ),
              Text(
                state.userRating == null
                    ? 'Not rated yet'
                    : 'You rated ${state.userRating} out of 5',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassButton(
          label: state.isFavorite
              ? 'Remove from favourites'
              : 'Add to favourites',
          icon: state.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          variant: GlassButtonVariant.secondary,
          expand: true,
          onPressed: state.favoriteBusy ? null : controller.toggleFavorite,
        ),
        const SizedBox(height: 16),
        IngredientList(ingredients: recipe.ingredients, owned: owned),
        const SizedBox(height: 12),
        StepList(steps: recipe.steps),
        const SizedBox(height: 12),
        NutritionTable(nutrition: recipe.nutrition),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }
}
