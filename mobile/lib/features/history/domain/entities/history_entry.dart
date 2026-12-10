import 'package:flutter/foundation.dart';

/// What the history knows about a rated recipe's catalogue entry.
@immutable
class HistoryRecipe {
  const HistoryRecipe({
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

/// One recipe the user rated.
@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.recipeId,
    required this.rating,
    required this.ratedAt,
    this.recipe,
  });

  final int recipeId;

  /// The user's stars, 1..5.
  final int rating;
  final DateTime ratedAt;

  /// Null when the recipe is no longer in the served catalogue.
  final HistoryRecipe? recipe;
}

/// One page of the history and the number of rated recipes in all.
@immutable
class HistoryEntriesPage {
  const HistoryEntriesPage({required this.entries, required this.total});

  final List<HistoryEntry> entries;
  final int total;
}
