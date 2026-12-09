import 'package:dio/dio.dart';

import '../../domain/entities/recipe_detail.dart';
import '../dto/recipe_dto.dart';

/// Typed client of the recipe, rating and favourite endpoints
/// (api/openapi.json 0.2.0). Throws [DioException]; the repositories map it.
class RecipeApi {
  const RecipeApi(this._dio);

  /// Largest page the API serves (`limit` maximum).
  static const pageSize = 100;

  final Dio _dio;

  /// `GET /recipes/{recipe_id}`.
  Future<RecipeDetail> recipe(int recipeId) async {
    final response =
        await _dio.get<Map<String, dynamic>>('/recipes/$recipeId');
    return RecipeDto.detail(response.data!);
  }

  /// `POST /ratings` (token required).
  Future<void> rate({required int recipeId, required int rating}) async {
    await _dio.post<Map<String, dynamic>>(
      '/ratings',
      data: <String, dynamic>{'recipe_id': recipeId, 'rating': rating},
    );
  }

  /// `POST /favorites/{recipe_id}`: 201 added, 200 already there.
  Future<void> addFavorite(int recipeId) async {
    await _dio.post<Map<String, dynamic>>('/favorites/$recipeId');
  }

  /// `DELETE /favorites/{recipe_id}`: always 204.
  Future<void> removeFavorite(int recipeId) async {
    await _dio.delete<void>('/favorites/$recipeId');
  }

  /// One page of `GET /me/favorites`.
  Future<({List<({int recipeId, int? rating})> items, int total})> favorites({
    required int offset,
  }) =>
      _page('/me/favorites', offset);

  /// One page of `GET /me/history` (newest rating first).
  Future<({List<({int recipeId, int? rating})> items, int total})> history({
    required int offset,
  }) =>
      _page('/me/history', offset);

  Future<({List<({int recipeId, int? rating})> items, int total})> _page(
    String path,
    int offset,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: <String, dynamic>{'offset': offset, 'limit': pageSize},
    );
    return RecipeDto.page(response.data!);
  }
}
