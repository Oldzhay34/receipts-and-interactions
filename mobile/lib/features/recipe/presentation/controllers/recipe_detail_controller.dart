import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/recipe_detail.dart';
import '../../domain/entities/recipe_failure.dart';
import '../../recipe_providers.dart';

/// Identifies one recipe detail screen. A value class: the provider family
/// needs equal keys for equal screens.
@immutable
class RecipeDetailRequest {
  const RecipeDetailRequest(this.recipeId, {this.knownUserRating});

  final int recipeId;

  /// The user's rating if the list already knew it (saves a request).
  final int? knownUserRating;

  @override
  bool operator ==(Object other) =>
      other is RecipeDetailRequest &&
      other.recipeId == recipeId &&
      other.knownUserRating == knownUserRating;

  @override
  int get hashCode => Object.hash(recipeId, knownUserRating);
}

/// What the recipe detail screen shows. Every screen state is one of these.
sealed class RecipeDetailState {
  const RecipeDetailState();
}

final class RecipeDetailLoading extends RecipeDetailState {
  const RecipeDetailLoading();
}

@immutable
final class RecipeDetailFailed extends RecipeDetailState {
  const RecipeDetailFailed(this.message, {this.canRetry = true});

  final String message;

  /// False when retrying cannot help (the recipe does not exist).
  final bool canRetry;
}

@immutable
final class RecipeDetailLoaded extends RecipeDetailState {
  const RecipeDetailLoaded({
    required this.recipe,
    this.userRating,
    this.isFavorite = false,
    this.ratingBusy = false,
    this.favoriteBusy = false,
    this.message,
  });

  final RecipeDetail recipe;

  /// The user's own rating (1..5), null if not rated.
  final int? userRating;
  final bool isFavorite;
  final bool ratingBusy;
  final bool favoriteBusy;

  /// Notice or error text above the actions (e.g. "Could not update").
  final String? message;

  RecipeDetailLoaded copyWith({
    int? userRating,
    bool? isFavorite,
    bool? ratingBusy,
    bool? favoriteBusy,
    String? message,
    bool clearMessage = false,
  }) {
    return RecipeDetailLoaded(
      recipe: recipe,
      userRating: userRating ?? this.userRating,
      isFavorite: isFavorite ?? this.isFavorite,
      ratingBusy: ratingBusy ?? this.ratingBusy,
      favoriteBusy: favoriteBusy ?? this.favoriteBusy,
      message: clearMessage ? null : (message ?? this.message),
    );
  }
}

final recipeDetailProvider = NotifierProvider.autoDispose
    .family<RecipeDetailController, RecipeDetailState, RecipeDetailRequest>(
  RecipeDetailController.new,
);

/// Loads a recipe with the user's own rating and favourite state, and sends
/// rating and favourite changes.
///
/// Changes are optimistic: the screen shows the new value at once and
/// returns to the previous, consistent value when the server refuses it.
class RecipeDetailController
    extends AutoDisposeFamilyNotifier<RecipeDetailState, RecipeDetailRequest> {
  static const _genericError = 'Something went wrong. Please try again.';

  bool _disposed = false;

  @override
  RecipeDetailState build(RecipeDetailRequest arg) {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(Future<void>.microtask(load));
    return const RecipeDetailLoading();
  }

  RecipeDetailLoaded? get _loaded {
    final current = state;
    return current is RecipeDetailLoaded ? current : null;
  }

  /// Loads the recipe, the user's rating and the favourite state. The recipe
  /// is required; the user's own state is optional (the recipe still shows
  /// when only that part fails).
  Future<void> load() async {
    if (_disposed) return;
    state = const RecipeDetailLoading();
    final id = arg.recipeId;
    final known = arg.knownUserRating;
    final recipeFuture = ref.read(getRecipeUseCaseProvider).call(id);
    final favoriteFuture = _optional<bool>(
      () => ref.read(isFavoriteUseCaseProvider).call(id),
    );
    final ratingFuture = known != null
        ? Future<({bool ok, int? value})>.value((ok: true, value: known))
        : _optional<int?>(
            () => ref.read(findUserRatingUseCaseProvider).call(id),
          );
    try {
      final recipe = await recipeFuture;
      final favorite = await favoriteFuture;
      final rating = await ratingFuture;
      if (_disposed) return;
      final complete = favorite.ok && rating.ok;
      state = RecipeDetailLoaded(
        recipe: recipe,
        userRating: rating.value,
        isFavorite: favorite.value ?? false,
        message: complete
            ? null
            : 'Your rating and favourite status could not be loaded.',
      );
    } on RecipeFailure catch (failure) {
      if (_disposed) return;
      state = RecipeDetailFailed(
        failure.message,
        canRetry: failure.kind != RecipeFailureKind.notFound,
      );
    } on Object {
      if (_disposed) return;
      state = const RecipeDetailFailed(_genericError);
    }
  }

  /// Favourite on/off. Shown at once; undone if the request fails.
  Future<void> toggleFavorite() async {
    final before = _loaded;
    if (before == null || before.favoriteBusy) return;
    final target = !before.isFavorite;
    state = before.copyWith(
      isFavorite: target,
      favoriteBusy: true,
      clearMessage: true,
    );
    try {
      await ref
          .read(setFavoriteUseCaseProvider)
          .call(recipeId: arg.recipeId, favorite: target);
      final now = _loaded;
      if (_disposed || now == null) return;
      state = now.copyWith(favoriteBusy: false);
    } on Object catch (error) {
      final now = _loaded;
      if (_disposed || now == null) return;
      state = now.copyWith(
        isFavorite: before.isFavorite,
        favoriteBusy: false,
        message: _messageOf(error, 'Could not update your favourites.'),
      );
    }
  }

  /// Rates 1..5 stars. Shown at once; undone if the request fails.
  Future<void> rate(int stars) async {
    final before = _loaded;
    if (before == null || before.ratingBusy || before.userRating == stars) {
      return;
    }
    state = before.copyWith(
      userRating: stars,
      ratingBusy: true,
      clearMessage: true,
    );
    try {
      await ref
          .read(rateRecipeUseCaseProvider)
          .call(recipeId: arg.recipeId, rating: stars);
      final now = _loaded;
      if (_disposed || now == null) return;
      state = now.copyWith(ratingBusy: false);
    } on Object catch (error) {
      final now = _loaded;
      if (_disposed || now == null) return;
      state = _revertRating(now, before.userRating).copyWith(
        ratingBusy: false,
        message: _messageOf(error, 'Could not save your rating.'),
      );
    }
  }

  /// `copyWith(userRating: null)` keeps the value, so "no rating" needs a
  /// fresh object.
  RecipeDetailLoaded _revertRating(RecipeDetailLoaded now, int? previous) {
    if (previous != null) return now.copyWith(userRating: previous);
    return RecipeDetailLoaded(
      recipe: now.recipe,
      isFavorite: now.isFavorite,
      favoriteBusy: now.favoriteBusy,
      ratingBusy: now.ratingBusy,
      message: now.message,
    );
  }

  String _messageOf(Object error, String fallback) =>
      error is RecipeFailure ? error.message : fallback;

  /// Runs [call]; any failure becomes "not loaded" instead of an error.
  Future<({bool ok, T? value})> _optional<T>(Future<T> Function() call) async {
    try {
      return (ok: true, value: await call());
    } on Object {
      return (ok: false, value: null);
    }
  }
}
