import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../../../core/widgets/recipe_row.dart';
import '../../../account/presentation/formatters.dart';
import '../../../recipe/presentation/formatters.dart';
import '../../domain/entities/favorite_entry.dart';

/// One favourite recipe with a button that removes it from the favourites.
class FavoriteRow extends StatelessWidget {
  const FavoriteRow({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onRemove,
  });

  final FavoriteEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final recipe = entry.recipe;
    final name = recipe?.name ?? 'Recipe no longer available';
    final added = formatDate(entry.addedAt);
    final average = recipe?.averageRating;
    return RecipeRow(
      title: name,
      onTap: recipe == null ? null : onOpen,
      semanticLabel: <String>[
        name,
        if (recipe?.minutes != null) formatMinutes(recipe?.minutes),
        'Added on $added',
      ].join('. '),
      details: <RecipeRowDetail>[
        if (recipe?.minutes != null)
          RecipeRowDetail(Icons.schedule, formatMinutes(recipe?.minutes)),
        if (average != null)
          RecipeRowDetail(
            Icons.star_rounded,
            '${formatRating(average)} (${recipe?.ratingCount})',
          ),
        RecipeRowDetail(Icons.event_outlined, added),
      ],
      trailing: Semantics(
        button: true,
        label: 'Remove $name from favorites',
        excludeSemantics: true,
        onTap: onRemove,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onRemove,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: GlassAccessibility.minTapTarget,
              minHeight: GlassAccessibility.minTapTarget,
            ),
            child: Center(
              child: Icon(
                Icons.favorite_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
