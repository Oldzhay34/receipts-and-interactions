import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a paged list shows. Every state of such a screen is one of these.
sealed class PagedState<T> {
  const PagedState();
}

/// The first page is on its way.
final class PagedLoading<T> extends PagedState<T> {
  const PagedLoading();
}

/// The first page failed.
@immutable
final class PagedError<T> extends PagedState<T> {
  const PagedError(this.message);

  final String message;
}

/// The list is empty.
final class PagedEmpty<T> extends PagedState<T> {
  const PagedEmpty();
}

/// At least one item. [total] is the server's count; [hasMore] says whether
/// further pages exist. [notice] is the text of a failed refresh or "load
/// more" (the list stays on screen).
@immutable
final class PagedLoaded<T> extends PagedState<T> {
  const PagedLoaded({
    required this.items,
    required this.total,
    this.loadingMore = false,
    this.notice,
  });

  final List<T> items;
  final int total;
  final bool loadingMore;
  final String? notice;

  bool get hasMore => items.length < total;

  PagedLoaded<T> copyWith({
    List<T>? items,
    int? total,
    bool? loadingMore,
    String? Function()? notice,
  }) =>
      PagedLoaded<T>(
        items: items ?? this.items,
        total: total ?? this.total,
        loadingMore: loadingMore ?? this.loadingMore,
        notice: notice == null ? this.notice : notice(),
      );
}

/// Offset/limit paging (`offset`, `limit`, `total` of the API) for a list
/// that reloads every time its screen opens (auto-dispose).
///
/// A subclass supplies [fetchPage] and [messageFor] and, in its own `build`,
/// watches whatever must reset the list (e.g. the signed-in user) before it
/// calls `super.build()`. Only state is held here; the work is the
/// subclass' use case.
abstract class PagedController<T> extends AutoDisposeNotifier<PagedState<T>> {
  /// Items per request.
  static const pageSize = 20;

  int _generation = 0;
  bool _disposed = false;

  /// One page starting at [offset]; throws on failure.
  Future<({List<T> items, int total})> fetchPage(int offset, int limit);

  /// User-facing text of [error].
  String messageFor(Object error);

  /// Identity of an item (e.g. its recipe id). Pages can overlap while the
  /// list changes under them (an item removed or added meanwhile), so an
  /// item whose key is already in the list is never added a second time.
  Object keyOf(T item) => item as Object;

  @override
  PagedState<T> build() {
    _disposed = false;
    _generation++;
    ref.onDispose(() => _disposed = true);
    unawaited(Future<void>.microtask(_loadFirst));
    return PagedLoading<T>();
  }

  bool _stale(int generation) => _disposed || generation != _generation;

  Future<void> _loadFirst() async {
    final generation = ++_generation;
    try {
      final page = await fetchPage(0, pageSize);
      if (_stale(generation)) return;
      state = page.items.isEmpty
          ? PagedEmpty<T>()
          : PagedLoaded<T>(items: page.items, total: page.total);
    } on Object catch (error) {
      if (_stale(generation)) return;
      state = PagedError<T>(messageFor(error));
    }
  }

  /// Start over with the spinner (first load, "Try again").
  Future<void> reload() async {
    state = PagedLoading<T>();
    await _loadFirst();
  }

  /// Pull to refresh: the list stays visible; a failure leaves it as it was
  /// and sets a notice.
  Future<void> refresh() async {
    if (_disposed) return;
    final current = state;
    if (current is! PagedLoaded<T>) return reload();
    final generation = ++_generation;
    try {
      final page = await fetchPage(0, pageSize);
      if (_stale(generation)) return;
      state = page.items.isEmpty
          ? PagedEmpty<T>()
          : PagedLoaded<T>(items: page.items, total: page.total);
    } on Object catch (error) {
      if (_stale(generation)) return;
      state = current.copyWith(
        loadingMore: false,
        notice: () => messageFor(error),
      );
    }
  }

  /// Appends the next page. Does nothing while one is loading or when the
  /// list is complete.
  Future<void> loadMore() async {
    if (_disposed) return;
    final current = state;
    if (current is! PagedLoaded<T> || current.loadingMore) return;
    if (!current.hasMore) {
      // A failed refresh of a complete list only leaves a notice to dismiss.
      if (current.notice != null) state = current.copyWith(notice: () => null);
      return;
    }
    final generation = _generation;
    state = current.copyWith(loadingMore: true, notice: () => null);
    try {
      final page = await fetchPage(current.items.length, pageSize);
      if (_stale(generation)) return;
      final latest = state;
      if (latest is! PagedLoaded<T>) return;
      final known = <Object>{for (final item in latest.items) keyOf(item)};
      final items = <T>[
        ...latest.items,
        for (final item in page.items)
          if (known.add(keyOf(item))) item,
      ];
      state = latest.copyWith(
        items: items,
        // A page that adds nothing although more were promised would loop
        // forever.
        total: items.length == latest.items.length ? items.length : page.total,
        loadingMore: false,
        notice: () => null,
      );
    } on Object catch (error) {
      if (_stale(generation)) return;
      final latest = state;
      if (latest is! PagedLoaded<T>) return;
      state = latest.copyWith(
        loadingMore: false,
        notice: () => messageFor(error),
      );
    }
  }

  /// Takes the first item matching [test] out of the list (optimistic
  /// removal) and tells where it was, so [restoreLocally] can put it back.
  ({int index, T item})? removeLocally(bool Function(T item) test) {
    final current = state;
    if (current is! PagedLoaded<T>) return null;
    final index = current.items.indexWhere(test);
    if (index < 0) return null;
    final items = <T>[...current.items]..removeAt(index);
    final total = current.total - 1;
    state = items.isEmpty && total <= 0
        ? PagedEmpty<T>()
        : current.copyWith(items: items, total: total);
    return (index: index, item: current.items[index]);
  }

  /// Undoes [removeLocally].
  void restoreLocally(({int index, T item}) removed) {
    final current = state;
    final items = current is PagedLoaded<T> ? <T>[...current.items] : <T>[];
    final total = current is PagedLoaded<T> ? current.total : 0;
    // A refresh that ran meanwhile may already have brought it back.
    final key = keyOf(removed.item);
    if (items.any((item) => keyOf(item) == key)) return;
    items.insert(math.min(removed.index, items.length), removed.item);
    state = PagedLoaded<T>(items: items, total: total + 1);
  }
}
