// Repository + DTO tests on a fake HTTP adapter (no network).

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/recipe/data/datasources/recipe_api.dart';
import 'package:food_recsys/features/recipe/data/repositories/recipe_repository_impl.dart';
import 'package:food_recsys/features/recipe/domain/entities/recipe_failure.dart';
import 'package:food_recsys/features/recommendation/data/datasources/recommendation_api.dart';
import 'package:food_recsys/features/recommendation/data/repositories/recommendation_repository_impl.dart';
import 'package:food_recsys/features/recommendation/domain/entities/minutes_bin.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation_failure.dart';

import '../../helpers/fake_http_adapter.dart';

Dio _dio(FakeHttpAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

Map<String, Object?> _recipeJson() => <String, Object?>{
      'recipe_id': 11,
      'name': 'Garlic lemon chicken',
      'minutes': 45,
      'minutes_bin': 'medium',
      'avg_rating': 4.5,
      'n_ratings': 120,
      'description': 'Bright and simple.',
      'ingredients': <String>['chicken', 'garlic'],
      'steps': <String>['Season.', 'Roast.'],
      'tags': <String>['dinner'],
      'n_steps': 2,
      'n_ingredients': 2,
      'nutrition': <String, Object?>{'calories': 310.5, 'sugar_pdv': null},
    };

Map<String, Object?> _page(List<int> ids, int total) => <String, Object?>{
      'items': <Object?>[
        for (final id in ids)
          <String, Object?>{
            'recipe_id': id,
            'rating': 5,
            'rated_at': '2026-12-01T00:00:00Z',
            'added_at': '2026-12-01T00:00:00Z',
          },
      ],
      'total': total,
      'offset': 0,
      'limit': 100,
    };

void main() {
  group('RecipeRepositoryImpl', () {
    test('getRecipe maps the contract fields', () async {
      final adapter = FakeHttpAdapter((_) => FakeResponse(200, _recipeJson()));
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      final recipe = await repo.getRecipe(11);

      expect(recipe.name, 'Garlic lemon chicken');
      expect(recipe.minutes, 45);
      expect(recipe.avgRating, 4.5);
      expect(recipe.ingredients, <String>['chicken', 'garlic']);
      expect(recipe.steps, <String>['Season.', 'Roast.']);
      expect(recipe.nutrition['calories'], 310.5);
      expect(recipe.nutrition['sugar_pdv'], isNull);
      expect(adapter.requests.single.path, '/recipes/11');
    });

    test('404 is notFound, 503 is unavailable, no answer is network',
        () async {
      for (final entry in <int, RecipeFailureKind>{
        404: RecipeFailureKind.notFound,
        503: RecipeFailureKind.unavailable,
        401: RecipeFailureKind.unauthorized,
      }.entries) {
        final adapter = FakeHttpAdapter(
          (_) => FakeResponse(entry.key, <String, Object?>{'detail': 'x'}),
        );
        final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
        await expectLater(
          repo.getRecipe(1),
          throwsA(
            isA<RecipeFailure>().having((f) => f.kind, 'kind', entry.value),
          ),
        );
      }
      final broken = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = _ThrowingAdapter();
      await expectLater(
        RecipeRepositoryImpl(RecipeApi(broken)).getRecipe(1),
        throwsA(
          isA<RecipeFailure>()
              .having((f) => f.kind, 'kind', RecipeFailureKind.network),
        ),
      );
    });

    test('rate sends the contract body', () async {
      final adapter = FakeHttpAdapter((_) => const FakeResponse(200, <String, Object?>{}));
      await RecipeRepositoryImpl(RecipeApi(_dio(adapter)))
          .rate(recipeId: 11, rating: 4);
      final request = adapter.to('/ratings').single;
      expect(request.method, 'POST');
      expect(request.data, <String, dynamic>{'recipe_id': 11, 'rating': 4});
    });

    test('rate retries once on 409 (concurrent duplicate write)', () async {
      var calls = 0;
      final adapter = FakeHttpAdapter((_) {
        calls++;
        return calls == 1
            ? const FakeResponse(409, <String, Object?>{'detail': 'retry'})
            : const FakeResponse(200, <String, Object?>{});
      });
      await RecipeRepositoryImpl(RecipeApi(_dio(adapter)))
          .rate(recipeId: 11, rating: 4);
      expect(adapter.to('/ratings').length, 2);
    });

    test('a second 409 is reported, not retried again', () async {
      final adapter = FakeHttpAdapter(
        (_) => const FakeResponse(409, <String, Object?>{'detail': 'retry'}),
      );
      await expectLater(
        RecipeRepositoryImpl(RecipeApi(_dio(adapter)))
            .rate(recipeId: 11, rating: 4),
        throwsA(isA<RecipeFailure>()),
      );
      expect(adapter.to('/ratings').length, 2);
    });

    test('add and remove favourite use POST and DELETE', () async {
      final adapter = FakeHttpAdapter((request) => request.method == 'DELETE'
          ? const FakeResponse(204)
          : const FakeResponse(201, <String, Object?>{}));
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      await repo.add(11);
      await repo.remove(11);
      expect(adapter.requests.map((r) => r.method), <String>['POST', 'DELETE']);
      expect(adapter.requests.every((r) => r.path == '/favorites/11'), isTrue);
    });

    test('isFavorite pages through the favourites', () async {
      final adapter = FakeHttpAdapter((request) {
        final offset = request.queryParameters['offset'] as int;
        return offset == 0
            ? FakeResponse(200, _page(<int>[1, 2], 3))
            : FakeResponse(200, _page(<int>[11], 3));
      });
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      expect(await repo.isFavorite(11), isTrue);
      expect(adapter.to('/me/favorites').length, 2);
    });

    test('isFavorite is false when the last page does not have it', () async {
      final adapter =
          FakeHttpAdapter((_) => FakeResponse(200, _page(<int>[1, 2], 2)));
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      expect(await repo.isFavorite(11), isFalse);
      expect(adapter.to('/me/favorites').length, 1);
    });

    test('ratingOf finds the rating in the history, null if absent', () async {
      final adapter =
          FakeHttpAdapter((_) => FakeResponse(200, _page(<int>[7, 11], 2)));
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      expect(await repo.ratingOf(11), 5);
      expect(await repo.ratingOf(99), isNull);
    });

    test('an empty page ends the search (no endless loop)', () async {
      final adapter =
          FakeHttpAdapter((_) => FakeResponse(200, _page(<int>[], 500)));
      final repo = RecipeRepositoryImpl(RecipeApi(_dio(adapter)));
      expect(await repo.isFavorite(1), isFalse);
      expect(adapter.requests.length, 1);
    });
  });

  group('RecommendationRepositoryImpl', () {
    Map<String, Object?> recommendJson() => <String, Object?>{
          'recommendations': <Object?>[
            <String, Object?>{
              'recipe_id': 11,
              'name': 'Garlic lemon chicken',
              'score': 0.9,
              'similarity': 0.8,
              'predicted_rating': 4.5,
              'rating_is_estimated': true,
              'minutes': 45,
              'minutes_bin': 'medium',
              'matched_ingredients': <String>['garlic'],
              'missing_ingredients': <String>['thyme'],
              'user_rating': 4,
            },
          ],
          'unknown_ingredients': <String>['zzz'],
          'mode': 'cold_start',
        };

    test('recommend sends the contract body and maps the answer', () async {
      final adapter = FakeHttpAdapter((_) => FakeResponse(200, recommendJson()));
      final repo = RecommendationRepositoryImpl(RecommendationApi(_dio(adapter)));
      final result = await repo.recommend(
        ingredients: <String>['garlic'],
        minutesBin: MinutesBin.quick,
        k: 5,
      );

      final body = adapter.to('/recommend').single.data as Map<String, dynamic>;
      expect(body['ingredients'], <String>['garlic']);
      expect(body['k'], 5);
      expect(body['minutes_bin'], 'quick');
      expect(result.mode, RecommendationMode.coldStart);
      expect(result.unknownIngredients, <String>['zzz']);
      final first = result.recommendations.single;
      expect(first.recipeId, 11);
      expect(first.ratingIsEstimated, isTrue);
      expect(first.minutesBin, MinutesBin.medium);
      expect(first.userRating, 4);
      expect(first.missingIngredients, <String>['thyme']);
    });

    test('without a filter the body has no minutes_bin', () async {
      final adapter = FakeHttpAdapter((_) => FakeResponse(200, recommendJson()));
      final repo = RecommendationRepositoryImpl(RecommendationApi(_dio(adapter)));
      await repo.recommend(ingredients: <String>['garlic']);
      final body = adapter.to('/recommend').single.data as Map<String, dynamic>;
      expect(body.containsKey('minutes_bin'), isFalse);
    });

    test('suggest reads the suggestions and sends q and limit', () async {
      final adapter = FakeHttpAdapter(
        (_) => const FakeResponse(200, <String, Object?>{
          'query': 'gar',
          'suggestions': <String>['garlic', 'garlic powder'],
        }),
      );
      final repo = RecommendationRepositoryImpl(RecommendationApi(_dio(adapter)));
      expect(
        await repo.suggestIngredients('gar', limit: 5),
        <String>['garlic', 'garlic powder'],
      );
      final query = adapter.requests.single.queryParameters;
      expect(query['q'], 'gar');
      expect(query['limit'], 5);
    });

    test('status codes map to failure kinds', () async {
      for (final entry in <int, RecommendationFailureKind>{
        422: RecommendationFailureKind.invalidInput,
        503: RecommendationFailureKind.unavailable,
        401: RecommendationFailureKind.unauthorized,
        500: RecommendationFailureKind.unknown,
      }.entries) {
        final adapter = FakeHttpAdapter(
          (_) => FakeResponse(entry.key, <String, Object?>{'detail': 'x'}),
        );
        final repo =
            RecommendationRepositoryImpl(RecommendationApi(_dio(adapter)));
        await expectLater(
          repo.recommend(ingredients: <String>['garlic']),
          throwsA(
            isA<RecommendationFailure>()
                .having((f) => f.kind, 'kind', entry.value),
          ),
        );
      }
    });
  });
}

/// Fails like a missing connection (no response).
class _ThrowingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'no connection',
    );
  }

  @override
  void close({bool force = false}) {}
}
