// Favourites API + repository on a fake HTTP adapter (no network).

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/favorites/data/datasources/favorites_api.dart';
import 'package:food_recsys/features/favorites/data/repositories/favorites_list_repository_impl.dart';
import 'package:food_recsys/features/favorites/domain/entities/favorites_failure.dart';

import '../../helpers/fake_http_adapter.dart';

Dio _dio(FakeHttpAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

FavoritesListRepositoryImpl _repository(FakeHttpAdapter adapter) =>
    FavoritesListRepositoryImpl(FavoritesApi(_dio(adapter)));

void main() {
  test('parses a page, including a recipe that left the catalogue', () async {
    final adapter = FakeHttpAdapter(
      (request) => const FakeResponse(200, <String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'recipe_id': 11,
            'added_at': '2026-12-01T10:00:00Z',
            'recipe': <String, Object?>{
              'recipe_id': 11,
              'name': 'Garlic lemon chicken',
              'minutes': null,
              'minutes_bin': null,
              'avg_rating': null,
              'n_ratings': 0,
            },
          },
          <String, Object?>{
            'recipe_id': 12,
            'added_at': '2026-11-30T10:00:00Z',
            'recipe': null,
          },
        ],
        'total': 2,
        'offset': 0,
        'limit': 20,
      }),
    );

    final page = await _repository(adapter).page(offset: 0, limit: 20);

    expect(page.total, 2);
    expect(page.entries.first.recipe?.name, 'Garlic lemon chicken');
    expect(page.entries.first.recipe?.minutes, isNull);
    expect(page.entries.first.recipe?.averageRating, isNull);
    expect(page.entries.first.addedAt, DateTime.utc(2026, 12, 1, 10));
    expect(page.entries.last.recipe, isNull);
    expect(
      adapter.to('/me/favorites').single.queryParameters,
      <String, Object?>{'offset': 0, 'limit': 20},
    );
  });

  test('add retries once on 409, remove calls DELETE', () async {
    var posts = 0;
    final adapter = FakeHttpAdapter((request) {
      if (request.method == 'POST') {
        posts++;
        return posts == 1
            ? const FakeResponse(409, <String, Object?>{'detail': 'retry'})
            : const FakeResponse(201, <String, Object?>{});
      }
      return const FakeResponse(204);
    });
    final repository = _repository(adapter);

    await repository.add(7);
    await repository.remove(7);

    expect(posts, 2);
    expect(adapter.to('/favorites/7').map((r) => r.method).toList(), <String>[
      'POST',
      'POST',
      'DELETE',
    ]);
  });

  test('maps 401 and a missing connection to failures', () async {
    Future<FavoritesFailureKind> kindOf(
      FakeResponse Function(RequestOptions) handler,
    ) async {
      try {
        await _repository(FakeHttpAdapter(handler)).remove(1);
      } on FavoritesFailure catch (failure) {
        return failure.kind;
      }
      fail('expected a FavoritesFailure');
    }

    expect(
      await kindOf((r) => const FakeResponse(401, <String, Object?>{'detail': 'no'})),
      FavoritesFailureKind.unauthorized,
    );
    expect(
      await kindOf(
        (r) => throw DioException(
          requestOptions: r,
          type: DioExceptionType.connectionError,
        ),
      ),
      FavoritesFailureKind.network,
    );
  });
}
