import 'dart:math' as math;

import 'package:food_recsys/features/favorites/domain/entities/favorite_entry.dart';
import 'package:food_recsys/features/favorites/domain/repositories/favorites_list_repository.dart';
import 'package:food_recsys/features/history/domain/entities/history_entry.dart';
import 'package:food_recsys/features/history/domain/repositories/history_repository.dart';

/// [count] rated recipes: `Recipe 0` (rated 5) ... newest first.
List<HistoryEntry> historyEntries(int count, {int nullRecipeAt = -1}) =>
    <HistoryEntry>[
      for (var i = 0; i < count; i++)
        HistoryEntry(
          recipeId: 100 + i,
          rating: 5 - i % 5,
          ratedAt: DateTime.utc(2026, 12, 1).subtract(Duration(days: i)),
          recipe: i == nullRecipeAt
              ? null
              : HistoryRecipe(
                  name: 'Recipe $i',
                  minutes: 30 + i,
                  averageRating: 4.25,
                  ratingCount: 10 + i,
                ),
        ),
    ];

/// [count] favourites: `Fav 0` ... newest first.
List<FavoriteEntry> favoriteEntries(int count, {int nullRecipeAt = -1}) =>
    <FavoriteEntry>[
      for (var i = 0; i < count; i++)
        FavoriteEntry(
          recipeId: 200 + i,
          addedAt: DateTime.utc(2026, 12, 2).subtract(Duration(days: i)),
          recipe: i == nullRecipeAt
              ? null
              : FavoriteRecipe(
                  name: 'Fav $i',
                  minutes: 20 + i,
                  averageRating: 3.5,
                  ratingCount: 5 + i,
                ),
        ),
    ];

class FakeHistoryRepository implements HistoryRepository {
  FakeHistoryRepository(this.entries);

  List<HistoryEntry> entries;

  /// Thrown by [page] when set.
  Object? error;

  /// When set, [page] waits for it.
  Future<void>? gate;

  /// The `offset` of every request, in order.
  final List<int> offsets = <int>[];

  @override
  Future<HistoryEntriesPage> page({
    required int offset,
    required int limit,
  }) async {
    offsets.add(offset);
    if (gate != null) await gate;
    if (error != null) throw error!;
    final start = math.min(offset, entries.length);
    final end = math.min(offset + limit, entries.length);
    return HistoryEntriesPage(
      entries: entries.sublist(start, end),
      total: entries.length,
    );
  }
}

class FakeFavoritesListRepository implements FavoritesListRepository {
  FakeFavoritesListRepository(this.entries);

  List<FavoriteEntry> entries;
  Object? error;
  Object? removeError;
  Future<void>? gate;

  /// When set, [remove] waits for it before it answers.
  Future<void>? removeGate;
  final List<int> offsets = <int>[];
  final List<int> removed = <int>[];
  final List<int> added = <int>[];

  @override
  Future<FavoriteEntriesPage> page({
    required int offset,
    required int limit,
  }) async {
    offsets.add(offset);
    if (gate != null) await gate;
    if (error != null) throw error!;
    final start = math.min(offset, entries.length);
    final end = math.min(offset + limit, entries.length);
    return FavoriteEntriesPage(
      entries: entries.sublist(start, end),
      total: entries.length,
    );
  }

  @override
  Future<void> add(int recipeId) async => added.add(recipeId);

  @override
  Future<void> remove(int recipeId) async {
    if (removeGate != null) await removeGate;
    if (removeError != null) throw removeError!;
    removed.add(recipeId);
    entries = <FavoriteEntry>[
      for (final entry in entries)
        if (entry.recipeId != recipeId) entry,
    ];
  }
}
