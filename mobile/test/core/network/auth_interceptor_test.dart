import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/config/app_config.dart';
import 'package:food_recsys/core/network/api_client.dart';
import 'package:food_recsys/core/network/auth_interceptor.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/features/auth/data/datasources/auth_api.dart';

import '../../helpers/fake_http_adapter.dart';

const _config = AppConfig(
  apiBaseUrl: 'http://api.test',
  timeout: Duration(seconds: 5),
);

const _old = TokenPair(accessToken: 'old-access', refreshToken: 'old-refresh');
const _new = TokenPair(accessToken: 'new-access', refreshToken: 'new-refresh');

class _Harness {
  _Harness(FakeResponse Function(RequestOptions) handler, {TokenPair? stored})
      : adapter = FakeHttpAdapter(handler),
        tokens = InMemoryTokenStore(stored) {
    final factory = ApiClientFactory(_config, adapter: adapter);
    final refreshApi = TokenRefreshApi(factory.plain());
    dio = factory.authenticated(
      tokens: tokens,
      refresh: refreshApi.refresh,
      onSessionExpired: () => expired++,
    );
  }

  final FakeHttpAdapter adapter;
  final InMemoryTokenStore tokens;
  late final Dio dio;
  int expired = 0;
}

String? _auth(RequestOptions r) => r.headers['Authorization'] as String?;

/// /me answers 200 only for the new token; /auth/refresh accepts old-refresh.
FakeResponse _server(RequestOptions r) {
  if (r.path == '/auth/refresh') {
    final body = r.data as Map<String, dynamic>;
    return body['refresh_token'] == 'old-refresh'
        ? FakeResponse(200, tokenJson('new-access', 'new-refresh'))
        : FakeResponse(401, errorJson('invalid token'));
  }
  if (r.path == '/me') {
    return _auth(r) == 'Bearer new-access'
        ? FakeResponse(200, userJson())
        : FakeResponse(401, errorJson('invalid token'));
  }
  return const FakeResponse(404);
}

void main() {
  test('adds the bearer token of the stored session', () async {
    final h = _Harness((_) => FakeResponse(200, userJson()), stored: _new);
    await h.dio.get<Object?>('/me');
    expect(_auth(h.adapter.requests.single), 'Bearer new-access');
  });

  test('public requests carry no token', () async {
    final h = _Harness((_) => FakeResponse(200, tokenJson('a', 'b')), stored: _new);
    await h.dio.post<Object?>(
      '/auth/login',
      data: <String, String>{'email': 'a@b.co', 'password': 'x'},
      options: Options(
        extra: <String, Object?>{AuthInterceptor.skipAuthKey: true},
      ),
    );
    expect(_auth(h.adapter.requests.single), isNull);
  });

  test('on 401 refreshes once, stores the new tokens and retries', () async {
    final h = _Harness(_server, stored: _old);
    final response = await h.dio.get<Map<String, dynamic>>('/me');
    expect(response.statusCode, 200);
    expect(h.adapter.to('/auth/refresh'), hasLength(1));
    expect(await h.tokens.read(), _new);
    expect(_auth(h.adapter.to('/me').last), 'Bearer new-access');
    expect(h.expired, 0);
  });

  test('concurrent 401s share one refresh', () async {
    final h = _Harness(_server, stored: _old);
    final results = await Future.wait(<Future<Response<Object?>>>[
      h.dio.get<Object?>('/me'),
      h.dio.get<Object?>('/me'),
      h.dio.get<Object?>('/me'),
    ]);
    expect(results.map((r) => r.statusCode), everyElement(200));
    expect(h.adapter.to('/auth/refresh'), hasLength(1));
  });

  test('failed refresh clears the session and passes the 401 on', () async {
    final h = _Harness(
      _server,
      stored: const TokenPair(accessToken: 'x', refreshToken: 'revoked'),
    );
    await expectLater(
      h.dio.get<Object?>('/me'),
      throwsA(
        isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 401),
      ),
    );
    expect(await h.tokens.read(), isNull);
    expect(h.expired, 1);
  });

  test('a second 401 after the retry is not retried again', () async {
    final h = _Harness(
      (r) => r.path == '/auth/refresh'
          ? FakeResponse(200, tokenJson('new-access', 'new-refresh'))
          : FakeResponse(401, errorJson('nope')),
      stored: _old,
    );
    await expectLater(h.dio.get<Object?>('/me'), throwsA(isA<DioException>()));
    expect(h.adapter.to('/me'), hasLength(2));
    expect(h.adapter.to('/auth/refresh'), hasLength(1));
  });

  test('a refresh that cannot reach the server keeps the session', () async {
    final h = _Harness(
      (r) {
        if (r.path == '/auth/refresh') {
          throw DioException(
            requestOptions: r,
            type: DioExceptionType.connectionError,
          );
        }
        return FakeResponse(401, errorJson('expired'));
      },
      stored: _old,
    );
    await expectLater(h.dio.get<Object?>('/me'), throwsA(isA<DioException>()));

    expect(await h.tokens.read(), _old);
    expect(h.expired, 0);
  });

  test('a refresh that gets a 5xx answer keeps the session', () async {
    final h = _Harness(
      (r) => r.path == '/auth/refresh'
          ? FakeResponse(503, errorJson('busy'))
          : FakeResponse(401, errorJson('expired')),
      stored: _old,
    );
    await expectLater(h.dio.get<Object?>('/me'), throwsA(isA<DioException>()));

    expect(await h.tokens.read(), _old);
    expect(h.expired, 0);
  });
}
