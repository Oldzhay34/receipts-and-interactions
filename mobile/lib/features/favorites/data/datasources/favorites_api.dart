import 'package:dio/dio.dart';

import '../../domain/entities/favorite_entry.dart';
import '../dto/favorites_dto.dart';

/// Client of the favourites endpoints (api/openapi.json 0.2.0). Throws
/// [DioException]; the repository maps it.
class FavoritesApi {
  const FavoritesApi(this._dio);

  final Dio _dio;

  /// `GET /me/favorites`.
  Future<FavoriteEntriesPage> page({required int offset, required int limit}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/me/favorites',
      queryParameters: <String, dynamic>{'offset': offset, 'limit': limit},
    );
    return FavoritesDto.page(response.data!);
  }

  /// `POST /favorites/{recipe_id}`: 201 added, 200 already there.
  Future<void> add(int recipeId) async {
    await _dio.post<Map<String, dynamic>>('/favorites/$recipeId');
  }

  /// `DELETE /favorites/{recipe_id}`: always 204.
  Future<void> remove(int recipeId) async {
    await _dio.delete<void>('/favorites/$recipeId');
  }
}
