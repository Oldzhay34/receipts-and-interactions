import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../domain/entities/history_entry.dart';
import '../../domain/entities/history_failure.dart';
import '../../domain/repositories/history_repository.dart';
import '../datasources/history_api.dart';

class HistoryRepositoryImpl implements HistoryRepository {
  const HistoryRepositoryImpl(this._api);

  final HistoryApi _api;

  @override
  Future<HistoryEntriesPage> page({required int offset, required int limit}) async {
    try {
      return await _api.page(offset: offset, limit: limit);
    } on DioException catch (error) {
      throw _failure(ApiException.fromDio(error));
    }
  }

  HistoryFailure _failure(ApiException error) {
    return switch (error.statusCode) {
      null => HistoryFailure(HistoryFailureKind.network, error.message),
      401 => const HistoryFailure(
          HistoryFailureKind.unauthorized,
          'Your session has ended. Please sign in again.',
        ),
      503 => const HistoryFailure(
          HistoryFailureKind.unavailable,
          'Your history is not available right now. Try again later.',
        ),
      _ => HistoryFailure(HistoryFailureKind.unknown, error.message),
    };
  }
}
