import '../../domain/entities/favorite_entry.dart';

/// JSON -> entities of `GET /me/favorites` (`FavoritesPage`, `FavoriteItem`,
/// `RecipeSummary`).
abstract final class FavoritesDto {
  static FavoriteEntriesPage page(Map<String, dynamic> json) {
    final items = json['items'] as List<dynamic>? ?? const <dynamic>[];
    return FavoriteEntriesPage(
      entries: <FavoriteEntry>[
        for (final item in items) entry(item as Map<String, dynamic>),
      ],
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  static FavoriteEntry entry(Map<String, dynamic> json) {
    final recipe = json['recipe'];
    return FavoriteEntry(
      recipeId: (json['recipe_id'] as num).toInt(),
      addedAt: DateTime.parse(json['added_at'] as String),
      recipe: recipe is Map<String, dynamic> ? _recipe(recipe) : null,
    );
  }

  static FavoriteRecipe _recipe(Map<String, dynamic> json) => FavoriteRecipe(
        name: json['name'] as String,
        minutes: (json['minutes'] as num?)?.toInt(),
        averageRating: (json['avg_rating'] as num?)?.toDouble(),
        ratingCount: (json['n_ratings'] as num?)?.toInt() ?? 0,
      );
}
