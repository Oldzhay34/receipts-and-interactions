import 'package:dio/dio.dart';

import '../../../../core/network/auth_interceptor.dart';
import '../../../../core/storage/token_store.dart';
import '../dto/auth_dto.dart';

/// Typed client of the auth endpoints (api/openapi.json 0.1.0).
///
/// [_dio] carries the [AuthInterceptor]; the public endpoints opt out of it
/// with [AuthInterceptor.skipAuthKey]. Errors are Dio's [DioException]; the
/// repository maps them to domain failures.
class AuthApi {
  const AuthApi(this._dio);

  final Dio _dio;

  static final Options _public = Options(
    extra: <String, Object?>{AuthInterceptor.skipAuthKey: true},
  );

  /// POST /auth/register -> 201 RegisterResponse (409 email taken).
  Future<RegisterResponseDto> register(RegisterRequestDto request) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/register',
      data: request.toJson(),
      options: _public,
    );
    return RegisterResponseDto.fromJson(response.data!);
  }

  /// POST /auth/login -> 200 TokenResponse (401 wrong credentials, 429 limit).
  Future<TokenResponseDto> login(LoginRequestDto request) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/login',
      data: request.toJson(),
      options: _public,
    );
    return TokenResponseDto.fromJson(response.data!);
  }

  /// GET /me -> 200 UserResponse (bearer token).
  Future<UserDto> me() async {
    final response = await _dio.get<Map<String, dynamic>>('/me');
    return UserDto.fromJson(response.data!);
  }

  /// DELETE /me -> 204 (bearer token).
  Future<void> deleteMe() async {
    await _dio.delete<void>('/me');
  }
}

/// POST /auth/refresh on a Dio WITHOUT the auth interceptor; used as the
/// interceptor's [TokenRefresher].
class TokenRefreshApi {
  const TokenRefreshApi(this._plainDio);

  final Dio _plainDio;

  Future<TokenPair> refresh(String refreshToken) async {
    final response = await _plainDio.post<Map<String, dynamic>>(
      '/auth/refresh',
      data: RefreshRequestDto(refreshToken).toJson(),
    );
    return TokenResponseDto.fromJson(response.data!).toTokenPair();
  }
}
