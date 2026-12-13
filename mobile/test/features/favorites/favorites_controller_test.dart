// Favourites list: paging and optimistic removal with rollback.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/paging/paged_controller.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';
import 'package:food_recsys/features/favorites/domain/entities/favorite_entry.dart';
import 'package:food_recsys/features/favorites/favorites_providers.dart';
import 'package:food_recsys/features/favorites/presentation/controllers/favorites_controller.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_library_repositories.dart';

Future<ProviderContainer> _container(
  FakeFavoritesListRepository repository,
) async {
  final container = await authContainer(
    FakeAuthRepository(signedIn: testUser),
    overrides: <Override>[
      favoritesListRepositoryProvider.overrideWithValue(repository),
    ],
  );
  await container.read(authControllerProvider.future);
  container.listen(favoritesProvider, (previous, next) {});
  return container;
}

PagedState<FavoriteEntry> _state(ProviderContainer container) =>
    container.read(favoritesProvider);

List<int> _ids(ProviderContainer container) => (_state(container)
        as PagedLoaded<FavoriteEntry>)
    .items
    .map((entry) => entry.recipeId)
    .toList();

void main() {
  test('pages through the favourites', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(25));
    final container = await _container(repository);
    await pumpEventQueue();
    expect(_ids(container), hasLength(20));

    await container.read(favoritesProvider.notifier).loadMore();

    expect(_ids(container), hasLength(25));
    expect(repository.offsets, <int>[0, 20]);
  });

  test('remove takes the row out at once and tells the server', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(3));
    final container = await _container(repository);
    await pumpEventQueue();

    final done = container.read(favoritesProvider.notifier).remove(201);
    // Optimistic: gone before the server answered.
    expect(_ids(container), <int>[200, 202]);

    expect(await done, isTrue);
    expect(repository.removed, <int>[201]);
    final state = _state(container) as PagedLoaded<FavoriteEntry>;
    expect(state.total, 2);
  });

  test('a refused removal puts the row back where it was', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(3))
      ..removeError = StateError('boom');
    final container = await _container(repository);
    await pumpEventQueue();

    final ok = await container.read(favoritesProvider.notifier).remove(201);

    expect(ok, isFalse);
    expect(_ids(container), <int>[200, 201, 202]);
    expect((_state(container) as PagedLoaded<FavoriteEntry>).total, 3);
  });

  test('removing the last favourite shows the empty state', () async {
    final container = await _container(
      FakeFavoritesListRepository(favoriteEntries(1)),
    );
    await pumpEventQueue();

    await container.read(favoritesProvider.notifier).remove(200);

    expect(_state(container), isA<PagedEmpty<FavoriteEntry>>());
  });

  test('a refused removal of the last favourite brings it back', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(1))
      ..removeError = StateError('boom');
    final container = await _container(repository);
    await pumpEventQueue();

    await container.read(favoritesProvider.notifier).remove(200);

    expect(_ids(container), <int>[200]);
  });

  test('a page that overlaps the list after a new favourite adds no double', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(45));
    final container = await _container(repository);
    await pumpEventQueue();

    // A favourite added elsewhere shifts every later row down by one, so the
    // next page starts with a row that is already on screen.
    repository.entries = <FavoriteEntry>[
      FavoriteEntry(recipeId: 999, addedAt: DateTime.utc(2026, 12, 3)),
      ...repository.entries,
    ];
    await container.read(favoritesProvider.notifier).loadMore();

    final ids = _ids(container);
    expect(ids.toSet(), hasLength(ids.length), reason: 'no row twice');
    expect(ids, hasLength(39), reason: 'one of 20 was already shown');
  });

  test('a failed removal after a refresh does not show the row twice', () async {
    final repository = FakeFavoritesListRepository(favoriteEntries(3))
      ..removeError = StateError('boom');
    final container = await _container(repository);
    await pumpEventQueue();

    final gate = Completer<void>();
    repository.removeGate = gate.future;
    final notifier = container.read(favoritesProvider.notifier);
    final removal = notifier.remove(201);
    // The server still has the row, so the refresh brings it back ...
    await notifier.refresh();
    expect(_ids(container), <int>[200, 201, 202]);
    // ... and then the removal fails and tries to put it back.
    gate.complete();
    expect(await removal, isFalse);

    expect(_ids(container), <int>[200, 201, 202]);
  });
}
