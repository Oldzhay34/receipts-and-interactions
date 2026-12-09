import 'package:flutter/foundation.dart';

/// A recipe as `GET /recipes/{id}` returns it (`RecipeDetail`).
@immutable
class RecipeDetail {
  const RecipeDetail({
    required this.recipeId,
    required this.name,
    this.minutes,
    this.minutesBin,
    this.avgRating,
    this.nRatings = 0,
    this.description,
    this.ingredients = const <String>[],
    this.steps = const <String>[],
    this.tags = const <String>[],
    this.nutrition = const <String, double?>{},
  });

  final int recipeId;
  final String name;

  /// Preparation time; null if unknown.
  final int? minutes;
  final String? minutesBin;

  /// Average of all users' ratings; null if nobody rated it.
  final double? avgRating;
  final int nRatings;
  final String? description;
  final List<String> ingredients;
  final List<String> steps;
  final List<String> tags;

  /// Nutrient name (API key, e.g. `calories`, `total_fat_pdv`) -> value.
  final Map<String, double?> nutrition;
}
