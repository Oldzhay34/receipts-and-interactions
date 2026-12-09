import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/entities/recommendation.dart';
import '../../domain/entities/recommendation_failure.dart';
import '../../recommendation_providers.dart';
import 'query_controller.dart';

/// What the result area shows. Every screen state is one of these.
sealed class RecommendationState {
  const RecommendationState();
}

/// Nothing searched yet.
final class RecommendationIdle extends RecommendationState {
  const RecommendationIdle();
}

final class RecommendationLoading extends RecommendationState {
  const RecommendationLoading();
}

/// At least one recipe.
@immutable
final class RecommendationLoaded extends RecommendationState {
  const RecommendationLoaded(this.result);

  final RecommendationResult result;
}

/// The search worked but found no recipe (e.g. no ingredient was known).
@immutable
final class RecommendationEmpty extends RecommendationState {
  const RecommendationEmpty({this.unknownIngredients = const <String>[]});

  final List<String> unknownIngredients;
}

@immutable
final class RecommendationError extends RecommendationState {
  const RecommendationError(this.message);

  final String message;
}

final recommendationProvider =
    NotifierProvider<RecommendationController, RecommendationState>(
  RecommendationController.new,
);

/// Runs `POST /recommend` for [recommendationQueryProvider]. A newer request
/// supersedes an older one: a slow answer to an old query never overwrites
/// the current state.
class RecommendationController extends Notifier<RecommendationState> {
  int _generation = 0;

  @override
  RecommendationState build() {
    // Another user's results are never shown to the next user.
    ref.watch(authControllerProvider.select((auth) => auth.valueOrNull?.id));
    _generation++;
    // Changing the time filter re-runs a search that was already made.
    ref.listen<RecommendationQuery>(recommendationQueryProvider, (
      previous,
      next,
    ) {
      if (previous != null &&
          previous.minutesBin != next.minutesBin &&
          state is! RecommendationIdle &&
          !next.isEmpty) {
        unawaited(search());
      }
    });
    return const RecommendationIdle();
  }

  /// Searches and shows the loading state meanwhile.
  Future<void> search() async {
    final query = ref.read(recommendationQueryProvider);
    final generation = ++_generation;
    state = const RecommendationLoading();
    await _load(query, generation);
  }

  /// Pull-to-refresh: keeps showing the current list until the new answer
  /// arrives. Without ingredients there is nothing to refresh.
  Future<void> refresh() async {
    final query = ref.read(recommendationQueryProvider);
    if (query.isEmpty) return;
    final generation = ++_generation;
    final current = state;
    if (current is! RecommendationLoaded && current is! RecommendationEmpty) {
      state = const RecommendationLoading();
    }
    await _load(query, generation);
  }

  Future<void> _load(RecommendationQuery query, int generation) async {
    try {
      final result = await ref.read(getRecommendationsUseCaseProvider).call(
            ingredients: query.ingredients,
            minutesBin: query.minutesBin,
          );
      if (generation != _generation) return;
      state = result.recommendations.isEmpty
          ? RecommendationEmpty(unknownIngredients: result.unknownIngredients)
          : RecommendationLoaded(result);
    } on RecommendationFailure catch (failure) {
      if (generation != _generation) return;
      state = RecommendationError(failure.message);
    } on Object {
      if (generation != _generation) return;
      state = const RecommendationError(
        'Something went wrong. Please try again.',
      );
    }
  }
}
