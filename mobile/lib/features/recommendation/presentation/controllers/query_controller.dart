import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/entities/minutes_bin.dart';
import '../../domain/usecases/recommendation_usecases.dart';

/// What the user is looking for: the ingredients they have and an optional
/// preparation-time filter.
@immutable
class RecommendationQuery {
  const RecommendationQuery({
    this.ingredients = const <String>[],
    this.minutesBin,
  });

  final List<String> ingredients;

  /// null = any preparation time.
  final MinutesBin? minutesBin;

  bool get isEmpty => ingredients.isEmpty;
  bool get isFull => ingredients.length >= RecommendationLimits.maxIngredients;

  RecommendationQuery copyWith({
    List<String>? ingredients,
    MinutesBin? minutesBin,
    bool clearMinutesBin = false,
  }) {
    return RecommendationQuery(
      ingredients: ingredients ?? this.ingredients,
      minutesBin: clearMinutesBin ? null : (minutesBin ?? this.minutesBin),
    );
  }
}

/// Outcome of [RecommendationQueryController.addIngredient].
enum AddIngredientResult { added, duplicate, blank, limitReached }

/// The query outlives the screen (the tab page is rebuilt when the user
/// switches tabs) and is reset when another user signs in.
final recommendationQueryProvider =
    NotifierProvider<RecommendationQueryController, RecommendationQuery>(
  RecommendationQueryController.new,
);

class RecommendationQueryController extends Notifier<RecommendationQuery> {
  @override
  RecommendationQuery build() {
    ref.watch(authControllerProvider.select((auth) => auth.valueOrNull?.id));
    return const RecommendationQuery();
  }

  AddIngredientResult addIngredient(String name) {
    final text = name.trim();
    if (text.isEmpty) return AddIngredientResult.blank;
    final lower = text.toLowerCase();
    if (state.ingredients.any((item) => item.toLowerCase() == lower)) {
      return AddIngredientResult.duplicate;
    }
    if (state.isFull) return AddIngredientResult.limitReached;
    state = state.copyWith(ingredients: <String>[...state.ingredients, text]);
    return AddIngredientResult.added;
  }

  void removeIngredient(String name) {
    state = state.copyWith(
      ingredients: <String>[
        for (final item in state.ingredients)
          if (item != name) item,
      ],
    );
  }

  void setMinutesBin(MinutesBin? bin) {
    state = bin == null
        ? state.copyWith(clearMinutesBin: true)
        : state.copyWith(minutesBin: bin);
  }
}
