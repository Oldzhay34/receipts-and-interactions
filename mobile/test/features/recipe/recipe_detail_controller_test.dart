// RecipeDetailController: loading, optimistic favourite and rating with
// rollback (the client-side "atomic" behaviour: a failed change returns to
// the previous, consistent state).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/recipe/domain/entities/recipe_failure.dart';
import 'package:food_recsys/features/recipe/presentation/controllers/recipe_detail_controller.dart';
import 'package:food_recsys/features/recipe/recipe_providers.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_recipe_repository.dart';

const _request = RecipeDetailRequest(11);

Future<ProviderContainer> _container(
  FakeRecipeRepository repository,
) {
  return authContainer(
    FakeAuthRepository(signedIn: testUser),
    overrides: <Override>[
      recipeRepositoryProvider.overrideWithValue(repository),
      ratingsRepositoryProvider.overrideWithValue(repository),
      favoritesRepositoryProvider.overrideWithValue(repository),
    ],
  );
}

Future<void> _wait([int ms = 20]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// Starts the notifier and waits for the first load.
Future<RecipeDetailLoaded> _loaded(
  ProviderContainer c, [
  RecipeDetailRequest request = _request,
]) async {
  final sub = c.listen(recipeDetailProvider(request), (_, __) {});
  addTearDown(sub.close);
  await _wait();
  final state = c.read(recipeDetailProvider(request));
  expect(state, isA<RecipeDetailLoaded>());
  return state as RecipeDetailLoaded;
}

RecipeDetailLoaded _now(ProviderContainer c) =>
    c.read(recipeDetailProvider(_request)) as RecipeDetailLoaded;

void main() {
  group('load', () {
    test('starts loading, then has recipe, rating and favourite', () async {
      final repo = FakeRecipeRepository(favorite: true, userRating: 4);
      final c = await _container(repo);
      final sub = c.listen(recipeDetailProvider(_request), (_, __) {});
      addTearDown(sub.close);
      expect(c.read(recipeDetailProvider(_request)), isA<RecipeDetailLoading>());
      await _wait();

      final state = _now(c);
      expect(state.recipe.name, 'Garlic lemon chicken');
      expect(state.userRating, 4);
      expect(state.isFavorite, isTrue);
      expect(state.message, isNull);
    });

    test('a rating the list already knew needs no history lookup', () async {
      final repo = FakeRecipeRepository(userRating: 1)
        ..libraryError = StateError('history must not be asked');
      final c = await _container(repo);
      final sub = c.listen(
        recipeDetailProvider(const RecipeDetailRequest(11, knownUserRating: 5)),
        (_, __) {},
      );
      addTearDown(sub.close);
      await _wait();

      final state = c.read(
        recipeDetailProvider(const RecipeDetailRequest(11, knownUserRating: 5)),
      ) as RecipeDetailLoaded;
      expect(state.userRating, 5);
    });

    test('404 is a failure that cannot be retried', () async {
      final repo = FakeRecipeRepository()
        ..getError = const RecipeFailure(
          RecipeFailureKind.notFound,
          'This recipe is no longer available.',
        );
      final c = await _container(repo);
      final sub = c.listen(recipeDetailProvider(_request), (_, __) {});
      addTearDown(sub.close);
      await _wait();

      final state = c.read(recipeDetailProvider(_request));
      expect(state, isA<RecipeDetailFailed>());
      expect((state as RecipeDetailFailed).canRetry, isFalse);
    });

    test('a network failure can be retried and then loads', () async {
      final repo = FakeRecipeRepository()..getError = recipeNetworkFailure;
      final c = await _container(repo);
      final sub = c.listen(recipeDetailProvider(_request), (_, __) {});
      addTearDown(sub.close);
      await _wait();
      final failed = c.read(recipeDetailProvider(_request));
      expect(failed, isA<RecipeDetailFailed>());
      expect((failed as RecipeDetailFailed).canRetry, isTrue);

      repo.getError = null;
      await c.read(recipeDetailProvider(_request).notifier).load();
      expect(c.read(recipeDetailProvider(_request)), isA<RecipeDetailLoaded>());
    });

    test('the recipe still shows when the user\'s own state cannot load',
        () async {
      final repo = FakeRecipeRepository()..libraryError = recipeNetworkFailure;
      final c = await _container(repo);
      final state = await _loaded(c);

      expect(state.recipe.name, 'Garlic lemon chicken');
      expect(state.isFavorite, isFalse);
      expect(state.userRating, isNull);
      expect(state.message, isNotNull);
    });
  });

  group('favourite (optimistic)', () {
    test('shows the new value at once and keeps it on success', () async {
      final gate = Completer<void>();
      final repo = FakeRecipeRepository()..gate = gate.future;
      final c = await _container(repo);
      await _loaded(c);

      final future = c.read(recipeDetailProvider(_request).notifier).toggleFavorite();
      // Before the server answered:
      expect(_now(c).isFavorite, isTrue);
      expect(_now(c).favoriteBusy, isTrue);

      gate.complete();
      await future;
      expect(_now(c).isFavorite, isTrue);
      expect(_now(c).favoriteBusy, isFalse);
      expect(repo.addCalls, 1);
    });

    test('ROLLBACK: a failed add returns to "not a favourite" with a message',
        () async {
      final repo = FakeRecipeRepository()..favoriteError = recipeNetworkFailure;
      final c = await _container(repo);
      await _loaded(c);

      await c.read(recipeDetailProvider(_request).notifier).toggleFavorite();

      final state = _now(c);
      expect(state.isFavorite, isFalse);
      expect(state.favoriteBusy, isFalse);
      expect(state.message, 'Could not reach the server.');
      expect(repo.favorite, isFalse);
    });

    test('ROLLBACK: a failed remove returns to "favourite"', () async {
      final repo = FakeRecipeRepository(favorite: true)
        ..favoriteError = StateError('boom');
      final c = await _container(repo);
      await _loaded(c);

      await c.read(recipeDetailProvider(_request).notifier).toggleFavorite();

      final state = _now(c);
      expect(state.isFavorite, isTrue);
      expect(state.favoriteBusy, isFalse);
      expect(state.message, 'Could not update your favourites.');
    });

    test('a second tap while the first is running is ignored', () async {
      final gate = Completer<void>();
      final repo = FakeRecipeRepository()..gate = gate.future;
      final c = await _container(repo);
      await _loaded(c);
      final controller = c.read(recipeDetailProvider(_request).notifier);

      final first = controller.toggleFavorite();
      await controller.toggleFavorite();
      gate.complete();
      await first;

      expect(repo.addCalls + repo.removeCalls, 1);
      expect(_now(c).isFavorite, isTrue);
    });

    test('a new success clears the old error message', () async {
      final repo = FakeRecipeRepository()..favoriteError = recipeNetworkFailure;
      final c = await _container(repo);
      await _loaded(c);
      final controller = c.read(recipeDetailProvider(_request).notifier);
      await controller.toggleFavorite();
      expect(_now(c).message, isNotNull);

      repo.favoriteError = null;
      await controller.toggleFavorite();
      expect(_now(c).message, isNull);
      expect(_now(c).isFavorite, isTrue);
    });
  });

  group('rating (optimistic)', () {
    test('shows the stars at once and keeps them on success', () async {
      final gate = Completer<void>();
      final repo = FakeRecipeRepository()..gate = gate.future;
      final c = await _container(repo);
      await _loaded(c);

      final future = c.read(recipeDetailProvider(_request).notifier).rate(4);
      expect(_now(c).userRating, 4);
      expect(_now(c).ratingBusy, isTrue);

      gate.complete();
      await future;
      expect(_now(c).userRating, 4);
      expect(_now(c).ratingBusy, isFalse);
      expect(repo.rated, <int>[4]);
    });

    test('ROLLBACK: a failed rating returns to the previous rating', () async {
      final repo = FakeRecipeRepository(userRating: 2)
        ..rateError = recipeNetworkFailure;
      final c = await _container(repo);
      await _loaded(c);

      await c.read(recipeDetailProvider(_request).notifier).rate(5);

      final state = _now(c);
      expect(state.userRating, 2);
      expect(state.ratingBusy, isFalse);
      expect(state.message, 'Could not reach the server.');
    });

    test('ROLLBACK: a failed first rating returns to "not rated"', () async {
      final repo = FakeRecipeRepository()..rateError = StateError('boom');
      final c = await _container(repo);
      await _loaded(c);

      await c.read(recipeDetailProvider(_request).notifier).rate(3);

      final state = _now(c);
      expect(state.userRating, isNull);
      expect(state.message, 'Could not save your rating.');
    });

    test('the same rating again sends nothing', () async {
      final repo = FakeRecipeRepository(userRating: 4);
      final c = await _container(repo);
      await _loaded(c);
      await c.read(recipeDetailProvider(_request).notifier).rate(4);
      expect(repo.rated, isEmpty);
    });

    test('a rating while another is being saved is ignored', () async {
      final gate = Completer<void>();
      final repo = FakeRecipeRepository()..gate = gate.future;
      final c = await _container(repo);
      await _loaded(c);
      final controller = c.read(recipeDetailProvider(_request).notifier);

      final first = controller.rate(2);
      await controller.rate(5);
      gate.complete();
      await first;

      expect(repo.rated, <int>[2]);
      expect(_now(c).userRating, 2);
    });

    test('the use case refuses stars outside 1..5', () async {
      final repo = FakeRecipeRepository();
      final c = await _container(repo);
      await _loaded(c);
      await c.read(recipeDetailProvider(_request).notifier).rate(6);

      // Refused before the repository was asked; the screen is consistent.
      expect(repo.rated, isEmpty);
      expect(_now(c).userRating, isNull);
      expect(_now(c).ratingBusy, isFalse);
    });
  });
}
