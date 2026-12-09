import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/datasources/recommendation_api.dart';
import 'data/repositories/recommendation_repository_impl.dart';
import 'domain/repositories/recommendation_repository.dart';
import 'domain/usecases/recommendation_usecases.dart';

/// Composition root of the recommendation feature. Uses the authenticated
/// client: with a session the server personalises the ranking and returns
/// the user's own ratings; without one it still answers.

final recommendationApiProvider = Provider<RecommendationApi>(
  (ref) => RecommendationApi(ref.watch(authenticatedDioProvider)),
);

final recommendationRepositoryProvider = Provider<RecommendationRepository>(
  (ref) => RecommendationRepositoryImpl(ref.watch(recommendationApiProvider)),
);

final suggestIngredientsUseCaseProvider = Provider<SuggestIngredientsUseCase>(
  (ref) => SuggestIngredientsUseCase(ref.watch(recommendationRepositoryProvider)),
);

final getRecommendationsUseCaseProvider = Provider<GetRecommendationsUseCase>(
  (ref) => GetRecommendationsUseCase(ref.watch(recommendationRepositoryProvider)),
);
