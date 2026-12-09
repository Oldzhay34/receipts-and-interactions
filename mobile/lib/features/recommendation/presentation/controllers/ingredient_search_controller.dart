import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/recommendation_failure.dart';
import '../../recommendation_providers.dart';

/// State of the ingredient autocomplete.
@immutable
class IngredientSearchState {
  const IngredientSearchState({
    this.query = '',
    this.suggestions = const <String>[],
    this.loading = false,
    this.failure,
  });

  /// The text the suggestions belong to.
  final String query;
  final List<String> suggestions;
  final bool loading;

  /// User-facing error of the last request.
  final String? failure;

  IngredientSearchState copyWith({
    String? query,
    List<String>? suggestions,
    bool? loading,
    String? failure,
    bool clearFailure = false,
  }) {
    return IngredientSearchState(
      query: query ?? this.query,
      suggestions: suggestions ?? this.suggestions,
      loading: loading ?? this.loading,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }
}

/// Wait after the last keystroke before asking the server (tests override it).
final ingredientSearchDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 300),
);

final ingredientSearchProvider = NotifierProvider.autoDispose<
    IngredientSearchController, IngredientSearchState>(
  IngredientSearchController.new,
);

/// Debounced `GET /ingredients/suggest`. Only the answer to the latest text
/// is used (older answers that arrive late are dropped).
class IngredientSearchController
    extends AutoDisposeNotifier<IngredientSearchState> {
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  @override
  IngredientSearchState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });
    return const IngredientSearchState();
  }

  void onQueryChanged(String text) {
    _timer?.cancel();
    final query = text.trim();
    final generation = ++_generation;
    if (query.isEmpty) {
      state = const IngredientSearchState();
      return;
    }
    state = state.copyWith(query: query, loading: true, clearFailure: true);
    _timer = Timer(
      ref.read(ingredientSearchDebounceProvider),
      () => _fetch(query, generation),
    );
  }

  /// Forgets the text and the suggestions (after an ingredient was added).
  void clear() {
    _timer?.cancel();
    _generation++;
    state = const IngredientSearchState();
  }

  Future<void> _fetch(String query, int generation) async {
    try {
      final suggestions =
          await ref.read(suggestIngredientsUseCaseProvider).call(query);
      if (_disposed || generation != _generation) return;
      state = state.copyWith(suggestions: suggestions, loading: false);
    } on RecommendationFailure catch (failure) {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(
        suggestions: const <String>[],
        loading: false,
        failure: failure.message,
      );
    } on Object {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(
        suggestions: const <String>[],
        loading: false,
        failure: 'Could not load suggestions.',
      );
    }
  }
}
