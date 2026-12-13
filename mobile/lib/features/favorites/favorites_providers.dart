import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/datasources/favorites_api.dart';
import 'data/repositories/favorites_list_repository_impl.dart';
import 'domain/repositories/favorites_list_repository.dart';
import 'domain/usecases/favorites_usecases.dart';

/// Composition root of the favourites feature (authenticated client).
final favoritesApiProvider = Provider<FavoritesApi>(
  (ref) => FavoritesApi(ref.watch(authenticatedDioProvider)),
);

final favoritesListRepositoryProvider = Provider<FavoritesListRepository>(
  (ref) => FavoritesListRepositoryImpl(ref.watch(favoritesApiProvider)),
);

final getFavoritesPageUseCaseProvider = Provider<GetFavoritesPageUseCase>(
  (ref) => GetFavoritesPageUseCase(ref.watch(favoritesListRepositoryProvider)),
);

final removeFavoriteUseCaseProvider = Provider<RemoveFavoriteUseCase>(
  (ref) => RemoveFavoriteUseCase(ref.watch(favoritesListRepositoryProvider)),
);

final restoreFavoriteUseCaseProvider = Provider<RestoreFavoriteUseCase>(
  (ref) => RestoreFavoriteUseCase(ref.watch(favoritesListRepositoryProvider)),
);
