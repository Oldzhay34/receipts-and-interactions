import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Canned response of [FakeHttpAdapter].
class FakeResponse {
  const FakeResponse(this.statusCode, [this.body]);

  final int statusCode;
  final Object? body;
}

/// HTTP adapter that answers from a handler instead of the network and
/// records every request it receives.
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  final FakeResponse Function(RequestOptions request) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  /// Requests to [path], in order.
  List<RequestOptions> to(String path) =>
      requests.where((r) => r.path == path).toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = handler(options);
    final body = response.body;
    if (body == null) {
      return ResponseBody.fromString('', response.statusCode);
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      response.statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// JSON bodies of the contract (api/openapi.json 0.1.0).
Map<String, Object?> tokenJson(String access, String refresh) =>
    <String, Object?>{
      'access_token': access,
      'refresh_token': refresh,
      'token_type': 'bearer',
      'expires_in': 900,
    };

Map<String, Object?> userJson({int id = 1, String email = 'ada@example.com'}) =>
    <String, Object?>{
      'id': id,
      'email': email,
      'display_name': 'Ada',
      'created_at': '2026-12-01T10:00:00+00:00',
    };

Map<String, Object?> errorJson(String detail) =>
    <String, Object?>{'detail': detail};
