// DTOs of api/openapi.json 0.1.0 (components/schemas), written by hand.
// Field names follow the JSON contract exactly.

import '../../../../core/storage/token_store.dart';
import '../../domain/entities/app_user.dart';

T _field<T>(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw FormatException('Field "$key" is missing or not a $T');
}

/// LoginRequest: email, password (1..128).
class LoginRequestDto {
  const LoginRequestDto({required this.email, required this.password});

  final String email;
  final String password;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'password': password,
      };
}

/// RegisterRequest: email, password (8..128), display_name (1..100).
class RegisterRequestDto {
  const RegisterRequestDto({
    required this.email,
    required this.password,
    required this.displayName,
  });

  final String email;
  final String password;
  final String displayName;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'password': password,
        'display_name': displayName,
      };
}

/// RefreshRequest: refresh_token.
class RefreshRequestDto {
  const RefreshRequestDto(this.refreshToken);

  final String refreshToken;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'refresh_token': refreshToken,
      };
}

/// TokenResponse: access_token, refresh_token, expires_in, token_type.
class TokenResponseDto {
  const TokenResponseDto({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.tokenType,
  });

  factory TokenResponseDto.fromJson(Map<String, dynamic> json) =>
      TokenResponseDto(
        accessToken: _field<String>(json, 'access_token'),
        refreshToken: _field<String>(json, 'refresh_token'),
        expiresIn: _field<int>(json, 'expires_in'),
        tokenType: json['token_type'] is String
            ? json['token_type'] as String
            : 'bearer',
      );

  final String accessToken;
  final String refreshToken;

  /// Access token lifetime in seconds.
  final int expiresIn;
  final String tokenType;

  TokenPair toTokenPair() =>
      TokenPair(accessToken: accessToken, refreshToken: refreshToken);
}

/// UserResponse: id, email, display_name, created_at (date-time).
class UserDto {
  const UserDto({
    required this.id,
    required this.email,
    required this.displayName,
    required this.createdAt,
  });

  factory UserDto.fromJson(Map<String, dynamic> json) => UserDto(
        id: _field<int>(json, 'id'),
        email: _field<String>(json, 'email'),
        displayName: _field<String>(json, 'display_name'),
        createdAt: DateTime.parse(_field<String>(json, 'created_at')),
      );

  final int id;
  final String email;
  final String displayName;
  final DateTime createdAt;

  AppUser toEntity() => AppUser(
        id: id,
        email: email,
        displayName: displayName,
        createdAt: createdAt,
      );
}

/// RegisterResponse: user, tokens.
class RegisterResponseDto {
  const RegisterResponseDto({required this.user, required this.tokens});

  factory RegisterResponseDto.fromJson(Map<String, dynamic> json) =>
      RegisterResponseDto(
        user: UserDto.fromJson(_field<Map<String, dynamic>>(json, 'user')),
        tokens: TokenResponseDto.fromJson(
          _field<Map<String, dynamic>>(json, 'tokens'),
        ),
      );

  final UserDto user;
  final TokenResponseDto tokens;
}
