import 'package:flutter/foundation.dart';

/// What the favourites list knows about a recipe of the catalogue.
@immutable
class FavoriteRecipe {
  const FavoriteRecipe({
    required this.name,
    this.minutes,
    this.averageRating,
    this.ratingCount = 0,
  });

  final String name;
  final int? minutes;
  final double? averageRating;
  final int ratingCount;
}

/// One favourite recipe.
@immutable
class FavoriteEntry {
  const FavoriteEntry({
    required this.recipeId,
    required this.addedAt,
    this.recipe,
  });

  final int recipeId;
  final DateTime addedAt;

  /// Null when the recipe is no longer in the served catalogue.
  final FavoriteRecipe? recipe;
}

/// One page of the favourites and the number of favourites in all.
@immutable
class FavoriteEntriesPage {
  const FavoriteEntriesPage({required this.entries, required this.total});

  final List<FavoriteEntry> entries;
  final int total;
}
