import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/storage/token_store.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/auth_failure.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_api.dart';
import '../dto/auth_dto.dart';

/// [AuthRepository] on top of [AuthApi] and the [TokenStore].
///
/// Tokens are written only after the server accepted the request; a failed
/// login therefore leaves the previous state untouched.
class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl({required AuthApi api, required TokenStore tokens})
      : _api = api,
        _tokens = tokens;

  final AuthApi _api;
  final TokenStore _tokens;

  @override
  Future<AppUser?> restoreSession() async {
    if (await _tokens.read() == null) return null;
    try {
      // The interceptor refreshes an expired access token by itself.
      return (await _api.me()).toEntity();
    } on DioException catch (e) {
      final error = ApiException.fromDio(e);
      if (error.statusCode == 401) {
        await _tokens.clear();
        return null;
      }
      throw _failure(error);
    }
  }

  @override
  Future<AppUser> login({
    required String email,
    required String password,
  }) async {
    try {
      final tokens = await _api.login(
        LoginRequestDto(email: email, password: password),
      );
      await _tokens.write(tokens.toTokenPair());
      return (await _api.me()).toEntity();
    } on DioException catch (e) {
      throw _failure(ApiException.fromDio(e));
    }
  }

  @override
  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    try {
      final result = await _api.register(
        RegisterRequestDto(
          email: email,
          password: password,
          displayName: displayName,
        ),
      );
      await _tokens.write(result.tokens.toTokenPair());
      return result.user.toEntity();
    } on DioException catch (e) {
      throw _failure(ApiException.fromDio(e));
    }
  }

  @override
  Future<void> logout() => _tokens.clear();

  @override
  Future<void> deleteAccount() async {
    try {
      await _api.deleteMe();
    } on DioException catch (e) {
      throw _failure(ApiException.fromDio(e));
    }
    await _tokens.clear();
  }

  static AuthFailure _failure(ApiException error) {
    final kind = switch (error.statusCode) {
      null => AuthFailureKind.network,
      401 => AuthFailureKind.invalidCredentials,
      409 => AuthFailureKind.emailTaken,
      422 => AuthFailureKind.invalidInput,
      429 => AuthFailureKind.tooManyAttempts,
      _ => AuthFailureKind.unknown,
    };
    return AuthFailure(kind, error.message);
  }
}
