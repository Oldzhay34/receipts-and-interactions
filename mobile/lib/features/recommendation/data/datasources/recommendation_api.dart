import 'package:dio/dio.dart';

import '../../domain/entities/minutes_bin.dart';
import '../../domain/entities/recommendation.dart';
import '../dto/recommendation_dto.dart';

/// Typed client of the recommendation endpoints (api/openapi.json 0.2.0).
/// Throws [DioException]; the repository maps it.
class RecommendationApi {
  const RecommendationApi(this._dio);

  final Dio _dio;

  /// `GET /ingredients/suggest`.
  Future<List<String>> suggest(String query, {required int limit}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/ingredients/suggest',
      queryParameters: <String, dynamic>{'q': query, 'limit': limit},
    );
    return RecommendationDto.suggestions(response.data!);
  }

  /// `POST /recommend` (the bearer token is optional; the authenticated
  /// client sends it when there is a session).
  Future<RecommendationResult> recommend({
    required List<String> ingredients,
    required int k,
    MinutesBin? minutesBin,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/recommend',
      data: RecommendationDto.request(
        ingredients: ingredients,
        k: k,
        minutesBin: minutesBin,
      ),
    );
    return RecommendationDto.result(response.data!);
  }
}
