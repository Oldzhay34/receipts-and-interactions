// History API + repository on a fake HTTP adapter (no network).

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/history/data/datasources/history_api.dart';
import 'package:food_recsys/features/history/data/repositories/history_repository_impl.dart';
import 'package:food_recsys/features/history/domain/entities/history_failure.dart';

import '../../helpers/fake_http_adapter.dart';

Dio _dio(FakeHttpAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

void main() {
  test('parses a page, including a recipe that left the catalogue', () async {
    final adapter = FakeHttpAdapter(
      (request) => const FakeResponse(200, <String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'recipe_id': 11,
            'rating': 4,
            'rated_at': '2026-12-01T10:00:00Z',
            'recipe': <String, Object?>{
              'recipe_id': 11,
              'name': 'Garlic lemon chicken',
              'minutes': 45,
              'minutes_bin': 'medium',
              'avg_rating': 4.5,
              'n_ratings': 120,
            },
          },
          <String, Object?>{
            'recipe_id': 12,
            'rating': 2,
            'rated_at': '2026-11-30T10:00:00Z',
            'recipe': null,
          },
        ],
        'total': 2,
        'offset': 0,
        'limit': 20,
      }),
    );
    final repository = HistoryRepositoryImpl(HistoryApi(_dio(adapter)));

    final page = await repository.page(offset: 0, limit: 20);

    expect(page.total, 2);
    expect(page.entries, hasLength(2));
    final first = page.entries.first;
    expect(first.recipeId, 11);
    expect(first.rating, 4);
    expect(first.ratedAt, DateTime.utc(2026, 12, 1, 10));
    expect(first.recipe?.name, 'Garlic lemon chicken');
    expect(first.recipe?.minutes, 45);
    expect(first.recipe?.averageRating, 4.5);
    expect(first.recipe?.ratingCount, 120);
    expect(page.entries.last.recipe, isNull);
  });

  test('sends offset and limit', () async {
    final adapter = FakeHttpAdapter(
      (request) => const FakeResponse(200, <String, Object?>{
        'items': <Object?>[],
        'total': 0,
        'offset': 40,
        'limit': 20,
      }),
    );
    await HistoryRepositoryImpl(HistoryApi(_dio(adapter)))
        .page(offset: 40, limit: 20);

    final request = adapter.to('/me/history').single;
    expect(request.queryParameters, <String, Object?>{'offset': 40, 'limit': 20});
  });

  test('maps 401, 503 and a missing connection to failures', () async {
    Future<HistoryFailureKind> kindOf(
      FakeResponse Function(RequestOptions) handler,
    ) async {
      final repository = HistoryRepositoryImpl(
        HistoryApi(_dio(FakeHttpAdapter(handler))),
      );
      try {
        await repository.page(offset: 0, limit: 20);
      } on HistoryFailure catch (failure) {
        return failure.kind;
      }
      fail('expected a HistoryFailure');
    }

    expect(
      await kindOf((r) => const FakeResponse(401, <String, Object?>{'detail': 'no'})),
      HistoryFailureKind.unauthorized,
    );
    expect(
      await kindOf((r) => const FakeResponse(503, <String, Object?>{'detail': 'x'})),
      HistoryFailureKind.unavailable,
    );
    expect(
      await kindOf(
        (r) => throw DioException(
          requestOptions: r,
          type: DioExceptionType.connectionError,
        ),
      ),
      HistoryFailureKind.network,
    );
  });
}
