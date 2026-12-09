import 'package:flutter/foundation.dart';

import 'minutes_bin.dart';

/// How the server ranked the list (`mode` of `POST /recommend`).
enum RecommendationMode {
  /// No token: ranked by ingredient similarity and popularity only.
  notPersonalized('not_personalized'),

  /// The user has a taste profile.
  personalized('personalized'),

  /// Signed in but no high rating yet: popularity is mixed in.
  coldStart('cold_start');

  const RecommendationMode(this.wireValue);

  final String wireValue;

  static RecommendationMode fromWire(String? value) {
    for (final mode in values) {
      if (mode.wireValue == value) return mode;
    }
    return RecommendationMode.notPersonalized;
  }
}

/// One recipe of the result list.
@immutable
class Recommendation {
  const Recommendation({
    required this.recipeId,
    required this.name,
    required this.score,
    this.similarity,
    this.predictedRating,
    this.ratingIsEstimated = false,
    this.minutes,
    this.minutesBin,
    this.matchedIngredients = const <String>[],
    this.missingIngredients = const <String>[],
    this.userRating,
  });

  final int recipeId;
  final String name;

  /// Ranking score, higher is better.
  final double score;

  /// Ingredient similarity to the query, 0..1.
  final double? similarity;

  /// Average rating, or an estimate when [ratingIsEstimated] (1..5).
  final double? predictedRating;
  final bool ratingIsEstimated;

  /// Preparation time in minutes; null if unknown.
  final int? minutes;
  final MinutesBin? minutesBin;
  final List<String> matchedIngredients;
  final List<String> missingIngredients;

  /// The signed-in user's own rating (1..5); null if not rated.
  final int? userRating;
}

/// Answer of `POST /recommend`.
@immutable
class RecommendationResult {
  const RecommendationResult({
    required this.recommendations,
    required this.unknownIngredients,
    required this.mode,
  });

  final List<Recommendation> recommendations;

  /// Query ingredients the model does not know (ignored by the server).
  final List<String> unknownIngredients;
  final RecommendationMode mode;
}
