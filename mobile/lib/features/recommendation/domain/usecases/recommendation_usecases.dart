import '../entities/minutes_bin.dart';
import '../entities/recommendation.dart';
import '../entities/recommendation_failure.dart';
import '../repositories/recommendation_repository.dart';

/// Limits of `RecommendRequest` / `GET /ingredients/suggest`
/// (api/openapi.json 0.2.0).
abstract final class RecommendationLimits {
  static const maxIngredients = 30;
  static const defaultResults = 10;
  static const maxQueryLength = 100;
  static const defaultSuggestions = 8;
}

/// Autocomplete for the ingredient field. A blank query needs no request.
class SuggestIngredientsUseCase {
  const SuggestIngredientsUseCase(this._repository);

  final RecommendationRepository _repository;

  Future<List<String>> call(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const <String>[];
    final bounded = text.length > RecommendationLimits.maxQueryLength
        ? text.substring(0, RecommendationLimits.maxQueryLength)
        : text;
    return _repository.suggestIngredients(
      bounded,
      limit: RecommendationLimits.defaultSuggestions,
    );
  }
}

/// Recommends recipes. Rejects an empty or too long ingredient list before
/// the request.
class GetRecommendationsUseCase {
  const GetRecommendationsUseCase(this._repository);

  final RecommendationRepository _repository;

  Future<RecommendationResult> call({
    required List<String> ingredients,
    MinutesBin? minutesBin,
  }) {
    if (ingredients.isEmpty) {
      throw const RecommendationFailure(
        RecommendationFailureKind.invalidInput,
        'Add at least one ingredient.',
      );
    }
    if (ingredients.length > RecommendationLimits.maxIngredients) {
      throw const RecommendationFailure(
        RecommendationFailureKind.invalidInput,
        'Use at most ${RecommendationLimits.maxIngredients} ingredients.',
      );
    }
    return _repository.recommend(
      ingredients: ingredients,
      minutesBin: minutesBin,
      k: RecommendationLimits.defaultResults,
    );
  }
}
