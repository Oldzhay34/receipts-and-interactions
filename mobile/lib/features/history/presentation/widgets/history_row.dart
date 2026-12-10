import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/recipe_row.dart';
import '../../../account/presentation/formatters.dart';
import '../../../recipe/presentation/formatters.dart';
import '../../domain/entities/history_entry.dart';

/// One rated recipe: its name, the user's stars and what is known about it.
class HistoryRow extends StatelessWidget {
  const HistoryRow({super.key, required this.entry, required this.onOpen});

  final HistoryEntry entry;
  final VoidCallback onOpen;

  /// Text of the stars: `You rated 4 of 5`.
  static String ratingText(int rating) => 'You rated $rating of 5';

  @override
  Widget build(BuildContext context) {
    final recipe = entry.recipe;
    final date = formatDate(entry.ratedAt);
    if (recipe == null) {
      return RecipeRow(
        title: 'Recipe no longer available',
        semanticLabel:
            'Recipe no longer available. ${ratingText(entry.rating)}. Rated on $date.',
        details: <RecipeRowDetail>[
          RecipeRowDetail(Icons.star_rounded, ratingText(entry.rating)),
          RecipeRowDetail(Icons.event_outlined, date),
        ],
      );
    }
    final average = recipe.averageRating;
    return RecipeRow(
      title: recipe.name,
      onTap: onOpen,
      semanticLabel: <String>[
        recipe.name,
        ratingText(entry.rating),
        if (recipe.minutes != null) formatMinutes(recipe.minutes),
        'Rated on $date',
      ].join('. '),
      details: <RecipeRowDetail>[
        RecipeRowDetail(Icons.star_rounded, ratingText(entry.rating)),
        if (recipe.minutes != null)
          RecipeRowDetail(Icons.schedule, formatMinutes(recipe.minutes)),
        if (average != null)
          RecipeRowDetail(
            Icons.people_outline,
            '${formatRating(average)} avg (${recipe.ratingCount})',
          ),
        RecipeRowDetail(Icons.event_outlined, date),
      ],
    );
  }
}
