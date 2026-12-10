import 'package:dio/dio.dart';

import '../../domain/entities/history_entry.dart';
import '../dto/history_dto.dart';

/// Client of `GET /me/history` (api/openapi.json 0.2.0). Throws
/// [DioException]; the repository maps it.
class HistoryApi {
  const HistoryApi(this._dio);

  final Dio _dio;

  Future<HistoryEntriesPage> page({required int offset, required int limit}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/me/history',
      queryParameters: <String, dynamic>{'offset': offset, 'limit': limit},
    );
    return HistoryDto.page(response.data!);
  }
}
