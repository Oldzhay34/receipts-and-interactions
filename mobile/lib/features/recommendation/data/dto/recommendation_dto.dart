import '../../domain/entities/minutes_bin.dart';
import '../../domain/entities/recommendation.dart';

/// Parsing of the `POST /recommend` response (`RecommendResponse`,
/// `RecommendationItem` of api/openapi.json 0.2.0). Field names are the
/// contract's.
abstract final class RecommendationDto {
  static RecommendationResult result(Map<String, dynamic> json) {
    final items = json['recommendations'] as List<dynamic>? ?? const <dynamic>[];
    return RecommendationResult(
      recommendations: <Recommendation>[
        for (final entry in items) recommendation(entry as Map<String, dynamic>),
      ],
      unknownIngredients: _strings(json['unknown_ingredients']),
      mode: RecommendationMode.fromWire(json['mode'] as String?),
    );
  }

  static Recommendation recommendation(Map<String, dynamic> json) {
    return Recommendation(
      recipeId: (json['recipe_id'] as num).toInt(),
      name: json['name'] as String,
      score: (json['score'] as num).toDouble(),
      similarity: (json['similarity'] as num?)?.toDouble(),
      predictedRating: (json['predicted_rating'] as num?)?.toDouble(),
      ratingIsEstimated: json['rating_is_estimated'] as bool? ?? false,
      minutes: (json['minutes'] as num?)?.toInt(),
      minutesBin: MinutesBin.fromWire(json['minutes_bin'] as String?),
      matchedIngredients: _strings(json['matched_ingredients']),
      missingIngredients: _strings(json['missing_ingredients']),
      userRating: (json['user_rating'] as num?)?.toInt(),
    );
  }

  /// Body of `POST /recommend`.
  static Map<String, dynamic> request({
    required List<String> ingredients,
    required int k,
    MinutesBin? minutesBin,
  }) {
    return <String, dynamic>{
      'ingredients': ingredients,
      'k': k,
      if (minutesBin != null) 'minutes_bin': minutesBin.wireValue,
    };
  }

  /// `suggestions` of `GET /ingredients/suggest`.
  static List<String> suggestions(Map<String, dynamic> json) =>
      _strings(json['suggestions']);

  static List<String> _strings(Object? value) {
    if (value is! List<dynamic>) return const <String>[];
    return <String>[for (final item in value) item.toString()];
  }
}
