import 'package:dio/dio.dart';

/// Transport-level error of the API, independent of Dio for the layers above.
///
/// [statusCode] is null for network errors (no response). [message] is the
/// server's `detail` text (ErrorResponse) or the joined messages of a 422
/// validation error (HTTPValidationError).
class ApiException implements Exception {
  const ApiException({required this.message, this.statusCode});

  factory ApiException.fromDio(DioException error) {
    final response = error.response;
    if (response == null) {
      return ApiException(
        message: switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout ||
          DioExceptionType.sendTimeout =>
            'The server did not answer in time.',
          _ => 'Could not reach the server.',
        },
      );
    }
    return ApiException(
      statusCode: response.statusCode,
      message: _detail(response.data) ?? 'Request failed (${response.statusCode}).',
    );
  }

  final int? statusCode;
  final String message;

  bool get isNetworkError => statusCode == null;

  static String? _detail(Object? body) {
    if (body is! Map<dynamic, dynamic>) return null;
    final detail = body['detail'];
    if (detail is String) return detail;
    if (detail is List) {
      final messages = <String>[
        for (final item in detail)
          if (item is Map<dynamic, dynamic> && item['msg'] is String)
            item['msg'] as String,
      ];
      return messages.isEmpty ? null : messages.join('\n');
    }
    return null;
  }

  @override
  String toString() => 'ApiException($statusCode, $message)';
}
