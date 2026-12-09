import 'package:food_recsys/features/recommendation/domain/entities/minutes_bin.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation_failure.dart';
import 'package:food_recsys/features/recommendation/domain/repositories/recommendation_repository.dart';

const sampleRecommendations = <Recommendation>[
  Recommendation(
    recipeId: 11,
    name: 'Garlic lemon chicken',
    score: 0.91,
    similarity: 0.82,
    predictedRating: 4.6,
    minutes: 45,
    minutesBin: MinutesBin.medium,
    matchedIngredients: <String>['chicken', 'garlic'],
    missingIngredients: <String>['thyme'],
    userRating: 4,
  ),
  Recommendation(
    recipeId: 12,
    name: 'Quick lemon pasta',
    score: 0.7,
    similarity: 0.5,
    predictedRating: 3.8,
    ratingIsEstimated: true,
    minutes: 20,
    minutesBin: MinutesBin.quick,
    matchedIngredients: <String>['lemon'],
  ),
];

const sampleResult = RecommendationResult(
  recommendations: sampleRecommendations,
  unknownIngredients: <String>[],
  mode: RecommendationMode.personalized,
);

/// In-memory [RecommendationRepository] for tests (no network, no timers).
class FakeRecommendationRepository implements RecommendationRepository {
  /// Answer of [recommend].
  RecommendationResult result = sampleResult;

  /// Answer of [suggestIngredients].
  List<String> suggestions = const <String>[];

  /// Thrown by [recommend] when set.
  Object? recommendError;

  /// Thrown by [suggestIngredients] when set.
  Object? suggestError;

  /// Replaces [recommend] (e.g. to answer later, out of order).
  Future<RecommendationResult> Function(
    List<String> ingredients,
    MinutesBin? bin,
  )? onRecommend;

  /// Replaces [suggestIngredients].
  Future<List<String>> Function(String query)? onSuggest;

  final List<List<String>> recommendIngredients = <List<String>>[];
  final List<MinutesBin?> recommendBins = <MinutesBin?>[];
  final List<String> suggestQueries = <String>[];

  int get recommendCalls => recommendIngredients.length;

  @override
  Future<List<String>> suggestIngredients(String query, {int limit = 10}) async {
    suggestQueries.add(query);
    final custom = onSuggest;
    if (custom != null) return custom(query);
    if (suggestError != null) throw suggestError!;
    return suggestions;
  }

  @override
  Future<RecommendationResult> recommend({
    required List<String> ingredients,
    MinutesBin? minutesBin,
    int k = 10,
  }) async {
    recommendIngredients.add(List<String>.of(ingredients));
    recommendBins.add(minutesBin);
    final custom = onRecommend;
    if (custom != null) return custom(ingredients, minutesBin);
    if (recommendError != null) throw recommendError!;
    return result;
  }
}

const networkFailure = RecommendationFailure(
  RecommendationFailureKind.network,
  'Could not reach the server.',
);
