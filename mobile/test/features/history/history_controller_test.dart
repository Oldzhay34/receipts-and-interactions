// Paging behaviour of the history list (offset/limit, load more, refresh,
// errors) through its controller.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/paging/paged_controller.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';
import 'package:food_recsys/features/history/domain/entities/history_entry.dart';
import 'package:food_recsys/features/history/domain/entities/history_failure.dart';
import 'package:food_recsys/features/history/history_providers.dart';
import 'package:food_recsys/features/history/presentation/controllers/history_controller.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_library_repositories.dart';

Future<ProviderContainer> _container(FakeHistoryRepository repository) async {
  final container = await authContainer(
    FakeAuthRepository(signedIn: testUser),
    overrides: <Override>[
      historyRepositoryProvider.overrideWithValue(repository),
    ],
  );
  // The session must be known first: a change of user resets the list.
  await container.read(authControllerProvider.future);
  // autoDispose: keep the list alive like its screen does.
  container.listen(historyProvider, (previous, next) {});
  return container;
}

PagedState<HistoryEntry> _state(ProviderContainer container) =>
    container.read(historyProvider);

void main() {
  test('starts loading, then shows the first page of 20', () async {
    final repository = FakeHistoryRepository(historyEntries(25));
    final container = await _container(repository);

    expect(_state(container), isA<PagedLoading<HistoryEntry>>());
    await pumpEventQueue();

    final state = _state(container) as PagedLoaded<HistoryEntry>;
    expect(state.items, hasLength(PagedController.pageSize));
    expect(state.total, 25);
    expect(state.hasMore, isTrue);
    expect(repository.offsets, <int>[0]);
  });

  test('loadMore appends the next page and stops at the end', () async {
    final repository = FakeHistoryRepository(historyEntries(25));
    final container = await _container(repository);
    await pumpEventQueue();

    await container.read(historyProvider.notifier).loadMore();
    final state = _state(container) as PagedLoaded<HistoryEntry>;
    expect(state.items, hasLength(25));
    expect(state.items.last.recipe?.name, 'Recipe 24');
    expect(state.hasMore, isFalse);
    expect(repository.offsets, <int>[0, 20]);

    await container.read(historyProvider.notifier).loadMore();
    expect(repository.offsets, <int>[0, 20], reason: 'nothing left to load');
  });

  test('loadMore while a page is loading does not ask twice', () async {
    final repository = FakeHistoryRepository(historyEntries(45));
    final container = await _container(repository);
    await pumpEventQueue();

    final gate = Completer<void>();
    repository.gate = gate.future;
    final notifier = container.read(historyProvider.notifier);
    final first = notifier.loadMore();
    final second = notifier.loadMore();
    gate.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(repository.offsets, <int>[0, 20]);
    expect((_state(container) as PagedLoaded<HistoryEntry>).items, hasLength(40));
  });

  test('no history gives the empty state', () async {
    final container = await _container(FakeHistoryRepository(<HistoryEntry>[]));
    await pumpEventQueue();

    expect(_state(container), isA<PagedEmpty<HistoryEntry>>());
  });

  test('a failed first page shows the message; reload recovers', () async {
    final repository = FakeHistoryRepository(historyEntries(3))
      ..error = const HistoryFailure(
        HistoryFailureKind.network,
        'Could not reach the server.',
      );
    final container = await _container(repository);
    await pumpEventQueue();

    final error = _state(container) as PagedError<HistoryEntry>;
    expect(error.message, 'Could not reach the server.');

    repository.error = null;
    await container.read(historyProvider.notifier).reload();
    expect((_state(container) as PagedLoaded<HistoryEntry>).items, hasLength(3));
  });

  test('a failed loadMore keeps the list and sets a notice', () async {
    final repository = FakeHistoryRepository(historyEntries(25));
    final container = await _container(repository);
    await pumpEventQueue();

    repository.error = StateError('boom');
    await container.read(historyProvider.notifier).loadMore();

    final state = _state(container) as PagedLoaded<HistoryEntry>;
    expect(state.items, hasLength(20));
    expect(state.loadingMore, isFalse);
    expect(state.notice, 'Something went wrong. Please try again.');

    repository.error = null;
    await container.read(historyProvider.notifier).loadMore();
    final recovered = _state(container) as PagedLoaded<HistoryEntry>;
    expect(recovered.items, hasLength(25));
    expect(recovered.notice, isNull);
  });

  test('refresh replaces the list; a failed refresh keeps it', () async {
    final repository = FakeHistoryRepository(historyEntries(3));
    final container = await _container(repository);
    await pumpEventQueue();

    repository.entries = historyEntries(5);
    await container.read(historyProvider.notifier).refresh();
    expect((_state(container) as PagedLoaded<HistoryEntry>).items, hasLength(5));

    repository.error = StateError('boom');
    await container.read(historyProvider.notifier).refresh();
    final state = _state(container) as PagedLoaded<HistoryEntry>;
    expect(state.items, hasLength(5));
    expect(state.notice, isNotNull);
  });

  test('a recipe that left the catalogue stays in the list', () async {
    final container = await _container(
      FakeHistoryRepository(historyEntries(3, nullRecipeAt: 1)),
    );
    await pumpEventQueue();

    final state = _state(container) as PagedLoaded<HistoryEntry>;
    expect(state.items[1].recipe, isNull);
    expect(state.items[1].rating, isNotNull);
  });

  test('a page that overlaps the list adds no double', () async {
    final repository = FakeHistoryRepository(historyEntries(45));
    final container = await _container(repository);
    await pumpEventQueue();

    repository.entries = <HistoryEntry>[
      HistoryEntry(recipeId: 999, rating: 3, ratedAt: DateTime.utc(2026, 12, 3)),
      ...repository.entries,
    ];
    await container.read(historyProvider.notifier).loadMore();

    final ids = (_state(container) as PagedLoaded<HistoryEntry>)
        .items
        .map((entry) => entry.recipeId)
        .toList();
    expect(ids.toSet(), hasLength(ids.length), reason: 'no row twice');
    expect(ids, hasLength(39), reason: 'one of 20 was already shown');
  });
}
