import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../storage/token_store.dart';
import 'auth_interceptor.dart';

/// Builds the Dio clients of the app.
///
/// * [plain]: no auth (used for /auth/refresh and for retries).
/// * [authenticated]: adds the bearer token and refreshes it on 401.
class ApiClientFactory {
  const ApiClientFactory(this.config, {this.adapter});

  final AppConfig config;

  /// Replaces the HTTP adapter (tests).
  final HttpClientAdapter? adapter;

  Dio plain() {
    final dio = Dio(
      BaseOptions(
        baseUrl: config.apiBaseUrl,
        connectTimeout: config.timeout,
        receiveTimeout: config.timeout,
        sendTimeout: config.timeout,
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
      ),
    );
    final custom = adapter;
    if (custom != null) dio.httpClientAdapter = custom;
    return dio;
  }

  Dio authenticated({
    required TokenStore tokens,
    required TokenRefresher refresh,
    void Function()? onSessionExpired,
  }) {
    final dio = plain();
    dio.interceptors.add(
      AuthInterceptor(
        tokens: tokens,
        refresh: refresh,
        retryClient: plain(),
        onSessionExpired: onSessionExpired,
      ),
    );
    return dio;
  }
}
