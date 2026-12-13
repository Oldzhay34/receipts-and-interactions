import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../domain/entities/favorite_entry.dart';
import '../../domain/entities/favorites_failure.dart';
import '../../domain/repositories/favorites_list_repository.dart';
import '../datasources/favorites_api.dart';

class FavoritesListRepositoryImpl implements FavoritesListRepository {
  const FavoritesListRepositoryImpl(this._api);

  final FavoritesApi _api;

  @override
  Future<FavoriteEntriesPage> page({required int offset, required int limit}) =>
      _guard(() => _api.page(offset: offset, limit: limit));

  @override
  Future<void> add(int recipeId) => _guard(() => _retryOnConflict(
        () => _api.add(recipeId),
      ));

  @override
  Future<void> remove(int recipeId) => _guard(() => _api.remove(recipeId));

  /// 409 means "a concurrent duplicate write; retry" (api/openapi.json).
  Future<T> _retryOnConflict<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      if (error.response?.statusCode != 409) rethrow;
      return call();
    }
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      throw _failure(ApiException.fromDio(error));
    }
  }

  FavoritesFailure _failure(ApiException error) {
    return switch (error.statusCode) {
      null => FavoritesFailure(FavoritesFailureKind.network, error.message),
      401 => const FavoritesFailure(
          FavoritesFailureKind.unauthorized,
          'Your session has ended. Please sign in again.',
        ),
      503 => const FavoritesFailure(
          FavoritesFailureKind.unavailable,
          'Your favorites are not available right now. Try again later.',
        ),
      _ => FavoritesFailure(FavoritesFailureKind.unknown, error.message),
    };
  }
}
