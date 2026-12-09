import '../entities/minutes_bin.dart';
import '../entities/recommendation.dart';

/// Ingredient search and recipe recommendations. Implemented in the data
/// layer; failures are thrown as `RecommendationFailure`.
abstract interface class RecommendationRepository {
  /// Ingredient names that match [query] (best matches first).
  Future<List<String>> suggestIngredients(String query, {int limit});

  /// Recipes for the ingredients the user has, best first.
  Future<RecommendationResult> recommend({
    required List<String> ingredients,
    MinutesBin? minutesBin,
    int k,
  });
}
