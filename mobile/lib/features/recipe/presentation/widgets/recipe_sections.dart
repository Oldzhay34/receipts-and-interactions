import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../domain/ingredient_names.dart';
import '../formatters.dart';

/// Ingredient list; the ones the user said they have are highlighted (icon,
/// bold text and a spoken "you have this").
class IngredientList extends StatelessWidget {
  const IngredientList({
    super.key,
    required this.ingredients,
    required this.owned,
  });

  final List<String> ingredients;

  /// The ingredients the user has, as the recommender names them. They are
  /// compared with the recipe's own wording after normalising both ("potatos"
  /// and "Potatoes" are "potato").
  final Set<String> owned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keys = ingredientKeys(owned);
    final haveCount = ingredients.where((i) => hasIngredient(i, keys)).length;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              'Ingredients (${ingredients.length})',
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (owned.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              'You have $haveCount of ${ingredients.length}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 8),
          for (final ingredient in ingredients)
            _IngredientRow(
              name: ingredient,
              owned: hasIngredient(ingredient, keys),
            ),
        ],
      ),
    );
  }
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow({required this.name, required this.owned});

  final String name;
  final bool owned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: owned ? '$name, you have this' : name,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              owned
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: owned
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: owned ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Numbered preparation steps.
class StepList extends StatelessWidget {
  const StepList({super.key, required this.steps});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              'Steps (${steps.length})',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            Semantics(
              container: true,
              label: 'Step ${i + 1}. ${steps[i]}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${i + 1}.',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Expanded(
                      child: Text(steps[i], style: theme.textTheme.bodyLarge),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Nutrient table (`nutrition` of the API; values the API has no number for
/// are skipped).
class NutritionTable extends StatelessWidget {
  const NutritionTable({super.key, required this.nutrition});

  final Map<String, double?> nutrition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <MapEntry<String, double>>[
      for (final entry in nutrition.entries)
        if (entry.value != null) MapEntry<String, double>(entry.key, entry.value!),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text('Nutrition', style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: 8),
          for (final row in rows)
            Semantics(
              container: true,
              label: '${nutrientLabel(row.key)}: ${formatNutrient(row.value)}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        nutrientLabel(row.key),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      formatNutrient(row.value),
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
