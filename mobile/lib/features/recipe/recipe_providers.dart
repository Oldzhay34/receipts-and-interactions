import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/datasources/recipe_api.dart';
import 'data/repositories/recipe_repository_impl.dart';
import 'domain/repositories/recipe_repositories.dart';
import 'domain/usecases/recipe_usecases.dart';

/// Composition root of the recipe feature (authenticated client: ratings and
/// favourites need the token).

final recipeApiProvider = Provider<RecipeApi>(
  (ref) => RecipeApi(ref.watch(authenticatedDioProvider)),
);

final _repositoryProvider = Provider<RecipeRepositoryImpl>(
  (ref) => RecipeRepositoryImpl(ref.watch(recipeApiProvider)),
);

final recipeRepositoryProvider = Provider<RecipeRepository>(
  (ref) => ref.watch(_repositoryProvider),
);
final ratingsRepositoryProvider = Provider<RatingsRepository>(
  (ref) => ref.watch(_repositoryProvider),
);
final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => ref.watch(_repositoryProvider),
);

final getRecipeUseCaseProvider = Provider<GetRecipeUseCase>(
  (ref) => GetRecipeUseCase(ref.watch(recipeRepositoryProvider)),
);
final rateRecipeUseCaseProvider = Provider<RateRecipeUseCase>(
  (ref) => RateRecipeUseCase(ref.watch(ratingsRepositoryProvider)),
);
final findUserRatingUseCaseProvider = Provider<FindUserRatingUseCase>(
  (ref) => FindUserRatingUseCase(ref.watch(ratingsRepositoryProvider)),
);
final isFavoriteUseCaseProvider = Provider<IsFavoriteUseCase>(
  (ref) => IsFavoriteUseCase(ref.watch(favoritesRepositoryProvider)),
);
final setFavoriteUseCaseProvider = Provider<SetFavoriteUseCase>(
  (ref) => SetFavoriteUseCase(ref.watch(favoritesRepositoryProvider)),
);
