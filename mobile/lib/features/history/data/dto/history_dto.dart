import '../../domain/entities/history_entry.dart';

/// JSON <-> entities of `GET /me/history` (`HistoryPage`, `RatedRecipeItem`,
/// `RecipeSummary`).
abstract final class HistoryDto {
  static HistoryEntriesPage page(Map<String, dynamic> json) {
    final items = json['items'] as List<dynamic>? ?? const <dynamic>[];
    return HistoryEntriesPage(
      entries: <HistoryEntry>[
        for (final item in items) entry(item as Map<String, dynamic>),
      ],
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  static HistoryEntry entry(Map<String, dynamic> json) {
    final recipe = json['recipe'];
    return HistoryEntry(
      recipeId: (json['recipe_id'] as num).toInt(),
      rating: (json['rating'] as num).toInt(),
      ratedAt: DateTime.parse(json['rated_at'] as String),
      recipe: recipe is Map<String, dynamic> ? _recipe(recipe) : null,
    );
  }

  static HistoryRecipe _recipe(Map<String, dynamic> json) => HistoryRecipe(
        name: json['name'] as String,
        minutes: (json['minutes'] as num?)?.toInt(),
        averageRating: (json['avg_rating'] as num?)?.toDouble(),
        ratingCount: (json['n_ratings'] as num?)?.toInt() ?? 0,
      );
}
