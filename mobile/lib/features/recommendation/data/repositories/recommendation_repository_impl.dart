import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../domain/entities/minutes_bin.dart';
import '../../domain/entities/recommendation.dart';
import '../../domain/entities/recommendation_failure.dart';
import '../../domain/repositories/recommendation_repository.dart';
import '../datasources/recommendation_api.dart';

class RecommendationRepositoryImpl implements RecommendationRepository {
  const RecommendationRepositoryImpl(this._api);

  final RecommendationApi _api;

  @override
  Future<List<String>> suggestIngredients(String query, {int limit = 10}) =>
      _guard(() => _api.suggest(query, limit: limit));

  @override
  Future<RecommendationResult> recommend({
    required List<String> ingredients,
    MinutesBin? minutesBin,
    int k = 10,
  }) =>
      _guard(
        () => _api.recommend(
          ingredients: ingredients,
          k: k,
          minutesBin: minutesBin,
        ),
      );

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      throw _failure(ApiException.fromDio(error));
    }
  }

  RecommendationFailure _failure(ApiException error) {
    final status = error.statusCode;
    if (status == null) {
      return RecommendationFailure(
        RecommendationFailureKind.network,
        error.message,
      );
    }
    return switch (status) {
      401 => const RecommendationFailure(
          RecommendationFailureKind.unauthorized,
          'Your session has ended. Please sign in again.',
        ),
      422 => RecommendationFailure(
          RecommendationFailureKind.invalidInput,
          error.message,
        ),
      503 => const RecommendationFailure(
          RecommendationFailureKind.unavailable,
          'Recommendations are not available right now. Try again later.',
        ),
      _ => RecommendationFailure(
          RecommendationFailureKind.unknown,
          error.message,
        ),
    };
  }
}
