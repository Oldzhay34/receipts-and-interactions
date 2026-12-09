// Notifier tests: query, ingredient autocomplete (debounce) and the result
// state machine.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';
import 'package:food_recsys/features/recommendation/domain/entities/minutes_bin.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation_failure.dart';
import 'package:food_recsys/features/recommendation/domain/usecases/recommendation_usecases.dart';
import 'package:food_recsys/features/recommendation/presentation/controllers/ingredient_search_controller.dart';
import 'package:food_recsys/features/recommendation/presentation/controllers/query_controller.dart';
import 'package:food_recsys/features/recommendation/presentation/controllers/recommendation_controller.dart';
import 'package:food_recsys/features/recommendation/recommendation_providers.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_recommendation_repository.dart';

Future<ProviderContainer> _container(
  FakeRecommendationRepository repository, {
  FakeAuthRepository? auth,
}) async {
  final container = await _build(repository, auth: auth);
  // Settle the session first: when it resolves, the signed-in user changes
  // and the controllers (correctly) start over.
  await container.read(authControllerProvider.future);
  return container;
}

Future<ProviderContainer> _build(
  FakeRecommendationRepository repository, {
  FakeAuthRepository? auth,
}) {
  return authContainer(
    auth ?? FakeAuthRepository(signedIn: testUser),
    overrides: <Override>[
      recommendationRepositoryProvider.overrideWithValue(repository),
      // Tests do not wait for the real 300 ms.
      ingredientSearchDebounceProvider.overrideWithValue(
        const Duration(milliseconds: 5),
      ),
    ],
  );
}

Future<void> _wait([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('RecommendationQueryController', () {
    test('adds, trims, rejects blanks and duplicates (any case)', () async {
      final c = await _container(FakeRecommendationRepository());
      final query = c.read(recommendationQueryProvider.notifier);

      expect(query.addIngredient('  garlic '), AddIngredientResult.added);
      expect(query.addIngredient('Garlic'), AddIngredientResult.duplicate);
      expect(query.addIngredient('   '), AddIngredientResult.blank);
      expect(c.read(recommendationQueryProvider).ingredients, <String>['garlic']);
    });

    test('stops at the contract limit of 30 ingredients', () async {
      final c = await _container(FakeRecommendationRepository());
      final query = c.read(recommendationQueryProvider.notifier);
      for (var i = 0; i < RecommendationLimits.maxIngredients; i++) {
        expect(query.addIngredient('item $i'), AddIngredientResult.added);
      }
      expect(query.addIngredient('one more'), AddIngredientResult.limitReached);
      expect(
        c.read(recommendationQueryProvider).ingredients.length,
        RecommendationLimits.maxIngredients,
      );
    });

    test('remove and minutes filter', () async {
      final c = await _container(FakeRecommendationRepository());
      final query = c.read(recommendationQueryProvider.notifier)
        ..addIngredient('garlic')
        ..addIngredient('lemon')
        ..removeIngredient('garlic')
        ..setMinutesBin(MinutesBin.quick);
      expect(c.read(recommendationQueryProvider).ingredients, <String>['lemon']);
      expect(c.read(recommendationQueryProvider).minutesBin, MinutesBin.quick);
      query.setMinutesBin(null);
      expect(c.read(recommendationQueryProvider).minutesBin, isNull);
    });
  });

  group('IngredientSearchController', () {
    test('debounce: rapid typing makes one request for the last text',
        () async {
      final repo = FakeRecommendationRepository()
        ..suggestions = <String>['garlic', 'garlic powder'];
      final c = await _container(repo);
      final sub = c.listen(ingredientSearchProvider, (_, __) {});
      addTearDown(sub.close);
      final search = c.read(ingredientSearchProvider.notifier);

      search
        ..onQueryChanged('g')
        ..onQueryChanged('ga')
        ..onQueryChanged('gar');
      expect(c.read(ingredientSearchProvider).loading, isTrue);
      await _wait();

      expect(repo.suggestQueries, <String>['gar']);
      final state = c.read(ingredientSearchProvider);
      expect(state.suggestions, <String>['garlic', 'garlic powder']);
      expect(state.loading, isFalse);
    });

    test('blank text clears the suggestions without a request', () async {
      final repo = FakeRecommendationRepository()
        ..suggestions = <String>['garlic'];
      final c = await _container(repo);
      final sub = c.listen(ingredientSearchProvider, (_, __) {});
      addTearDown(sub.close);
      final search = c.read(ingredientSearchProvider.notifier)
        ..onQueryChanged('gar');
      await _wait();
      search.onQueryChanged('  ');
      await _wait();

      expect(repo.suggestQueries, <String>['gar']);
      expect(c.read(ingredientSearchProvider).suggestions, isEmpty);
    });

    test('a late answer to an older text is dropped', () async {
      final slow = Completer<List<String>>();
      final repo = FakeRecommendationRepository()
        ..onSuggest = (query) async {
          if (query == 'ga') return slow.future;
          return <String>['garlic'];
        };
      final c = await _container(repo);
      final sub = c.listen(ingredientSearchProvider, (_, __) {});
      addTearDown(sub.close);
      final search = c.read(ingredientSearchProvider.notifier)
        ..onQueryChanged('ga');
      await _wait();
      search.onQueryChanged('gar');
      await _wait();
      slow.complete(<String>['gammon']);
      await _wait();

      expect(c.read(ingredientSearchProvider).suggestions, <String>['garlic']);
    });

    test('a failed request shows a message and no suggestions', () async {
      final repo = FakeRecommendationRepository()..suggestError = networkFailure;
      final c = await _container(repo);
      final sub = c.listen(ingredientSearchProvider, (_, __) {});
      addTearDown(sub.close);
      c.read(ingredientSearchProvider.notifier).onQueryChanged('gar');
      await _wait();

      final state = c.read(ingredientSearchProvider);
      expect(state.failure, 'Could not reach the server.');
      expect(state.suggestions, isEmpty);
      expect(state.loading, isFalse);
    });
  });

  group('RecommendationController', () {
    test('starts idle', () async {
      final c = await _container(FakeRecommendationRepository());
      expect(c.read(recommendationProvider), isA<RecommendationIdle>());
    });

    test('search: loading, then the loaded list', () async {
      final repo = FakeRecommendationRepository();
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier)
        ..addIngredient('chicken')
        ..setMinutesBin(MinutesBin.medium);

      final future = c.read(recommendationProvider.notifier).search();
      expect(c.read(recommendationProvider), isA<RecommendationLoading>());
      await future;

      final state = c.read(recommendationProvider);
      expect(state, isA<RecommendationLoaded>());
      expect(
        (state as RecommendationLoaded).result.recommendations.length,
        2,
      );
      expect(repo.recommendIngredients.single, <String>['chicken']);
      expect(repo.recommendBins.single, MinutesBin.medium);
    });

    test('no recipes: empty state keeps the unknown ingredients', () async {
      final repo = FakeRecommendationRepository()
        ..result = const RecommendationResult(
          recommendations: <Recommendation>[],
          unknownIngredients: <String>['zzz'],
          mode: RecommendationMode.notPersonalized,
        );
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier).addIngredient('zzz');
      await c.read(recommendationProvider.notifier).search();

      final state = c.read(recommendationProvider);
      expect(state, isA<RecommendationEmpty>());
      expect((state as RecommendationEmpty).unknownIngredients, <String>['zzz']);
    });

    test('failure: error state with the message; search works again', () async {
      final repo = FakeRecommendationRepository()
        ..recommendError = networkFailure;
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier).addIngredient('chicken');
      await c.read(recommendationProvider.notifier).search();
      final state = c.read(recommendationProvider);
      expect(state, isA<RecommendationError>());
      expect((state as RecommendationError).message, networkFailure.message);

      repo.recommendError = null;
      await c.read(recommendationProvider.notifier).search();
      expect(c.read(recommendationProvider), isA<RecommendationLoaded>());
    });

    test('an unexpected error also ends in the error state', () async {
      final repo = FakeRecommendationRepository()
        ..recommendError = StateError('boom');
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier).addIngredient('chicken');
      await c.read(recommendationProvider.notifier).search();
      expect(c.read(recommendationProvider), isA<RecommendationError>());
    });

    test('no ingredients: invalid input, no request', () async {
      final repo = FakeRecommendationRepository();
      final c = await _container(repo);
      await c.read(recommendationProvider.notifier).search();
      final state = c.read(recommendationProvider);
      expect(state, isA<RecommendationError>());
      expect(
        (state as RecommendationError).message,
        'Add at least one ingredient.',
      );
      expect(repo.recommendCalls, 0);
    });

    test('a slow older answer never overwrites the newer one', () async {
      final slow = Completer<RecommendationResult>();
      final repo = FakeRecommendationRepository()
        ..onRecommend = (ingredients, bin) async {
          if (ingredients.contains('old')) return slow.future;
          return sampleResult;
        };
      final c = await _container(repo);
      final query = c.read(recommendationQueryProvider.notifier)
        ..addIngredient('old');
      final first = c.read(recommendationProvider.notifier).search();
      query
        ..removeIngredient('old')
        ..addIngredient('new');
      await c.read(recommendationProvider.notifier).search();
      slow.complete(
        const RecommendationResult(
          recommendations: <Recommendation>[],
          unknownIngredients: <String>[],
          mode: RecommendationMode.notPersonalized,
        ),
      );
      await first;

      expect(c.read(recommendationProvider), isA<RecommendationLoaded>());
    });

    test('refresh keeps the list on screen while it reloads', () async {
      final gate = Completer<void>();
      final repo = FakeRecommendationRepository();
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier).addIngredient('chicken');
      await c.read(recommendationProvider.notifier).search();

      repo.onRecommend = (_, __) async {
        await gate.future;
        return sampleResult;
      };
      final refresh = c.read(recommendationProvider.notifier).refresh();
      expect(c.read(recommendationProvider), isA<RecommendationLoaded>());
      gate.complete();
      await refresh;
      expect(repo.recommendCalls, 2);
    });

    test('refresh without ingredients does nothing', () async {
      final repo = FakeRecommendationRepository();
      final c = await _container(repo);
      await c.read(recommendationProvider.notifier).refresh();
      expect(repo.recommendCalls, 0);
      expect(c.read(recommendationProvider), isA<RecommendationIdle>());
    });

    test('changing the time filter re-runs a search that was made', () async {
      final repo = FakeRecommendationRepository();
      final c = await _container(repo);
      c.read(recommendationQueryProvider.notifier).addIngredient('chicken');
      // Keep the notifier (and its listener) alive.
      final sub = c.listen(recommendationProvider, (_, __) {});
      addTearDown(sub.close);

      // Before any search: no request.
      c.read(recommendationQueryProvider.notifier).setMinutesBin(MinutesBin.quick);
      await _wait();
      expect(repo.recommendCalls, 0);

      await c.read(recommendationProvider.notifier).search();
      c.read(recommendationQueryProvider.notifier).setMinutesBin(MinutesBin.long);
      await _wait();
      expect(repo.recommendCalls, 2);
      expect(repo.recommendBins.last, MinutesBin.long);
    });

    test('results do not survive a change of user', () async {
      final auth = FakeAuthRepository(signedIn: testUser);
      final repo = FakeRecommendationRepository();
      final c = await _container(repo, auth: auth);
      final sub = c.listen(recommendationProvider, (_, __) {});
      addTearDown(sub.close);
      c.read(recommendationQueryProvider.notifier).addIngredient('chicken');
      await c.read(recommendationProvider.notifier).search();
      expect(c.read(recommendationProvider), isA<RecommendationLoaded>());

      await c.read(authControllerProvider.notifier).logout();
      await _wait();

      expect(c.read(recommendationProvider), isA<RecommendationIdle>());
      expect(c.read(recommendationQueryProvider).ingredients, isEmpty);
    });
  });

  group('use cases', () {
    test('GetRecommendationsUseCase rejects more than 30 ingredients', () {
      final useCase = GetRecommendationsUseCase(FakeRecommendationRepository());
      expect(
        () => useCase.call(
          ingredients: List<String>.generate(31, (i) => 'item $i'),
        ),
        throwsA(
          isA<RecommendationFailure>().having(
            (f) => f.kind,
            'kind',
            RecommendationFailureKind.invalidInput,
          ),
        ),
      );
    });

    test('SuggestIngredientsUseCase needs no request for blank text',
        () async {
      final repo = FakeRecommendationRepository();
      expect(await SuggestIngredientsUseCase(repo).call('   '), isEmpty);
      expect(repo.suggestQueries, isEmpty);
    });
  });
}
