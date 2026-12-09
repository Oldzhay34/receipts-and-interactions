import 'package:flutter/foundation.dart';

/// Route of the recipe detail page.
abstract final class RecipeRoutes {
  /// go_router pattern (`:id` = recipe id).
  static const pattern = '/recipe/:id';

  static String location(int recipeId) => '/recipe/$recipeId';
}

/// What the list already knows about a recipe; passed as the route's `extra`
/// so the detail page can show it before (and without) its own requests.
@immutable
class RecipeDetailArgs {
  const RecipeDetailArgs({
    this.name,
    this.ownedIngredients = const <String>{},
    this.userRating,
  });

  /// Title shown while the recipe loads.
  final String? name;

  /// The recipe's ingredients the user said they have (highlighted).
  final Set<String> ownedIngredients;

  /// The user's own rating, if the list knew it.
  final int? userRating;
}
