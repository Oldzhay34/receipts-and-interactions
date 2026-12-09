import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/config/app_config.dart';
import 'package:food_recsys/core/network/api_client.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/features/auth/data/datasources/auth_api.dart';
import 'package:food_recsys/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/domain/validators.dart';

import '../../helpers/fake_http_adapter.dart';

const _config = AppConfig(apiBaseUrl: 'http://api.test', timeout: Duration(seconds: 5));

({AuthRepositoryImpl repo, InMemoryTokenStore tokens, FakeHttpAdapter adapter})
    _build(FakeResponse Function(RequestOptions) handler, {TokenPair? stored}) {
  final adapter = FakeHttpAdapter(handler);
  final tokens = InMemoryTokenStore(stored);
  final factory = ApiClientFactory(_config, adapter: adapter);
  final dio = factory.authenticated(
    tokens: tokens,
    refresh: TokenRefreshApi(factory.plain()).refresh,
  );
  return (
    repo: AuthRepositoryImpl(api: AuthApi(dio), tokens: tokens),
    tokens: tokens,
    adapter: adapter,
  );
}

Matcher _failure(AuthFailureKind kind) =>
    throwsA(isA<AuthFailure>().having((f) => f.kind, 'kind', kind));

void main() {
  group('AuthRepositoryImpl', () {
    test('login stores the tokens and returns the user from GET /me', () async {
      final h = _build((r) => switch (r.path) {
            '/auth/login' => FakeResponse(200, tokenJson('a1', 'r1')),
            '/me' => FakeResponse(200, userJson(id: 7)),
            _ => const FakeResponse(404),
          });
      final user = await h.repo.login(email: 'ada@example.com', password: 'pw');
      expect(user.id, 7);
      expect(user.displayName, 'Ada');
      expect(
        await h.tokens.read(),
        const TokenPair(accessToken: 'a1', refreshToken: 'r1'),
      );
      expect(h.adapter.to('/auth/login').single.data, <String, dynamic>{
        'email': 'ada@example.com',
        'password': 'pw',
      });
    });

    test('wrong password -> invalidCredentials, nothing stored', () async {
      final h = _build((_) => FakeResponse(401, errorJson('invalid credentials')));
      await expectLater(
        h.repo.login(email: 'ada@example.com', password: 'bad'),
        _failure(AuthFailureKind.invalidCredentials),
      );
      expect(await h.tokens.read(), isNull);
      expect(h.adapter.to('/auth/refresh'), isEmpty); // login is public
    });

    test('rate limit -> tooManyAttempts with the server message', () async {
      final h = _build((_) => FakeResponse(429, errorJson('too many attempts')));
      await expectLater(
        h.repo.login(email: 'ada@example.com', password: 'bad'),
        throwsA(
          isA<AuthFailure>()
              .having((f) => f.kind, 'kind', AuthFailureKind.tooManyAttempts)
              .having((f) => f.message, 'message', 'too many attempts'),
        ),
      );
    });

    test('register sends display_name and stores the tokens', () async {
      final h = _build((_) => FakeResponse(201, <String, Object?>{
            'user': userJson(id: 3),
            'tokens': tokenJson('a2', 'r2'),
          }));
      final user = await h.repo.register(
        email: 'ada@example.com',
        password: 'long-password',
        displayName: 'Ada',
      );
      expect(user.id, 3);
      expect((await h.tokens.read())!.accessToken, 'a2');
      final body = h.adapter.requests.single.data as Map<String, dynamic>;
      expect(body['display_name'], 'Ada');
    });

    test('register with a taken email -> emailTaken', () async {
      final h = _build((_) => FakeResponse(409, errorJson('email already registered')));
      await expectLater(
        h.repo.register(
          email: 'ada@example.com',
          password: 'long-password',
          displayName: 'Ada',
        ),
        _failure(AuthFailureKind.emailTaken),
      );
    });

    test('restoreSession without tokens makes no request', () async {
      final h = _build((_) => FakeResponse(200, userJson()));
      expect(await h.repo.restoreSession(), isNull);
      expect(h.adapter.requests, isEmpty);
    });

    test('restoreSession with a dead session clears the tokens', () async {
      final h = _build(
        (_) => FakeResponse(401, errorJson('invalid token')),
        stored: const TokenPair(accessToken: 'a', refreshToken: 'r'),
      );
      expect(await h.repo.restoreSession(), isNull);
      expect(await h.tokens.read(), isNull);
    });

    test('network error -> network failure', () async {
      final adapter = FakeHttpAdapter((r) => throw DioException.connectionError(
            requestOptions: r,
            reason: 'offline',
          ));
      final tokens = InMemoryTokenStore();
      final factory = ApiClientFactory(_config, adapter: adapter);
      final repo = AuthRepositoryImpl(
        api: AuthApi(
          factory.authenticated(
            tokens: tokens,
            refresh: TokenRefreshApi(factory.plain()).refresh,
          ),
        ),
        tokens: tokens,
      );
      await expectLater(
        repo.login(email: 'ada@example.com', password: 'pw'),
        _failure(AuthFailureKind.network),
      );
    });

    test('deleteAccount calls DELETE /me, then forgets the session', () async {
      final h = _build(
        (r) => r.method == 'DELETE' && r.path == '/me'
            ? const FakeResponse(204)
            : const FakeResponse(404),
        stored: const TokenPair(accessToken: 'a', refreshToken: 'r'),
      );
      await h.repo.deleteAccount();
      expect(h.adapter.requests.single.method, 'DELETE');
      expect(await h.tokens.read(), isNull);
    });

    test('failed deleteAccount keeps the session', () async {
      final h = _build(
        (_) => FakeResponse(500, errorJson('boom')),
        stored: const TokenPair(accessToken: 'a', refreshToken: 'r'),
      );
      await expectLater(h.repo.deleteAccount(), _failure(AuthFailureKind.unknown));
      expect(await h.tokens.read(), isNotNull);
    });
  });

  group('AuthValidators (contract limits)', () {
    test('email', () {
      expect(AuthValidators.email(''), isNotNull);
      expect(AuthValidators.email('no-at-sign'), isNotNull);
      expect(AuthValidators.email(' ada@example.com '), isNull);
    });

    test('new password 8..128', () {
      expect(AuthValidators.newPassword('x' * 7), isNotNull);
      expect(AuthValidators.newPassword('x' * 8), isNull);
      expect(AuthValidators.newPassword('x' * 129), isNotNull);
    });

    test('display name 1..100 after trimming', () {
      expect(AuthValidators.displayName('   '), isNotNull);
      expect(AuthValidators.displayName('x' * 101), isNotNull);
      expect(AuthValidators.displayName(' Ada '), isNull);
    });
  });
}
