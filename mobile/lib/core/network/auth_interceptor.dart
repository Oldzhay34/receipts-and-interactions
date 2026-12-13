import 'package:dio/dio.dart';

import '../storage/token_store.dart';

/// Exchanges a refresh token for a new token pair (POST /auth/refresh).
typedef TokenRefresher = Future<TokenPair> Function(String refreshToken);

/// Adds `Authorization: Bearer <access>` to every request and, on a 401,
/// refreshes the tokens once and retries the request.
///
/// * Requests flagged with [skipAuthKey] in `options.extra` (login, register,
///   refresh) get no header and are never retried.
/// * Errors are handled one at a time ([QueuedInterceptor]); when several
///   requests fail together, the first one refreshes and the others retry
///   with the token that is now stored, without a second refresh.
/// * The retry goes through [retryClient], a Dio WITHOUT this interceptor, so a
///   second 401 cannot loop.
/// * If the server REJECTS the refresh (e.g. the refresh token was revoked),
///   the tokens are deleted and [onSessionExpired] is called; the original
///   401 is passed on.
/// * If the refresh fails for another reason (no connection, timeout, a 5xx
///   answer), the session is kept so a short outage does not sign the user
///   out; the original 401 is passed on and the next request tries again.
class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor({
    required TokenStore tokens,
    required TokenRefresher refresh,
    required Dio retryClient,
    this.onSessionExpired,
  })  : _tokens = tokens,
        _refresh = refresh,
        _retryClient = retryClient;

  static const skipAuthKey = 'skip_auth';
  static const _retriedKey = 'auth_retried';

  final TokenStore _tokens;
  final TokenRefresher _refresh;
  final Dio _retryClient;
  final void Function()? onSessionExpired;

  static String _bearer(String token) => 'Bearer $token';

  /// No answer at all, a server error or throttling: says nothing about
  /// whether the refresh token is still valid.
  static bool _isTransient(DioException failure) {
    final status = failure.response?.statusCode;
    return status == null || status >= 500 || status == 429;
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra[skipAuthKey] != true) {
      final tokens = await _tokens.read();
      if (tokens != null) {
        options.headers['Authorization'] = _bearer(tokens.accessToken);
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    final unauthorized = err.response?.statusCode == 401;
    if (!unauthorized ||
        request.extra[skipAuthKey] == true ||
        request.extra[_retriedKey] == true) {
      handler.next(err);
      return;
    }

    final stored = await _tokens.read();
    if (stored == null) {
      onSessionExpired?.call();
      handler.next(err);
      return;
    }

    var current = stored;
    final sentWith = request.headers['Authorization'];
    if (sentWith == _bearer(stored.accessToken)) {
      // This request used the latest token: refresh it.
      try {
        current = await _refresh(stored.refreshToken);
        await _tokens.write(current);
      } on DioException catch (failure) {
        if (!_isTransient(failure)) {
          await _tokens.clear();
          onSessionExpired?.call();
        }
        handler.next(err);
        return;
      } on Object {
        // Not an answer of the server (e.g. the token store failed): the
        // session is not proven invalid, so keep it.
        handler.next(err);
        return;
      }
    }
    // Otherwise another request refreshed meanwhile: just retry.

    request.headers['Authorization'] = _bearer(current.accessToken);
    request.extra[_retriedKey] = true;
    try {
      handler.resolve(await _retryClient.fetch<dynamic>(request));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}
