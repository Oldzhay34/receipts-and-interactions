import '../../domain/entities/recipe_detail.dart';

/// Parsing of the recipe, rating and favourite responses (field names of
/// api/openapi.json 0.2.0).
abstract final class RecipeDto {
  /// `RecipeDetail`.
  static RecipeDetail detail(Map<String, dynamic> json) {
    final nutrition = <String, double?>{};
    final raw = json['nutrition'];
    if (raw is Map<dynamic, dynamic>) {
      raw.forEach((key, value) {
        nutrition[key.toString()] = (value as num?)?.toDouble();
      });
    }
    return RecipeDetail(
      recipeId: (json['recipe_id'] as num).toInt(),
      name: json['name'] as String,
      minutes: (json['minutes'] as num?)?.toInt(),
      minutesBin: json['minutes_bin'] as String?,
      avgRating: (json['avg_rating'] as num?)?.toDouble(),
      nRatings: (json['n_ratings'] as num?)?.toInt() ?? 0,
      description: json['description'] as String?,
      ingredients: _strings(json['ingredients']),
      steps: _strings(json['steps']),
      tags: _strings(json['tags']),
      nutrition: nutrition,
    );
  }

  /// One page of `HistoryPage` / `FavoritesPage`: the `recipe_id` of every item
  /// and, for the history, its `rating`.
  static ({List<({int recipeId, int? rating})> items, int total}) page(
    Map<String, dynamic> json,
  ) {
    final items = json['items'] as List<dynamic>? ?? const <dynamic>[];
    return (
      items: <({int recipeId, int? rating})>[
        for (final entry in items) _pageItem(entry as Map<String, dynamic>),
      ],
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  static ({int recipeId, int? rating}) _pageItem(Map<String, dynamic> item) => (
        recipeId: (item['recipe_id'] as num).toInt(),
        rating: (item['rating'] as num?)?.toInt(),
      );

  static List<String> _strings(Object? value) {
    if (value is! List<dynamic>) return const <String>[];
    return <String>[for (final item in value) item.toString()];
  }
}
