import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'data/datasources/history_api.dart';
import 'data/repositories/history_repository_impl.dart';
import 'domain/repositories/history_repository.dart';
import 'domain/usecases/get_history_page.dart';

/// Composition root of the history feature (authenticated client).
final historyApiProvider = Provider<HistoryApi>(
  (ref) => HistoryApi(ref.watch(authenticatedDioProvider)),
);

final historyRepositoryProvider = Provider<HistoryRepository>(
  (ref) => HistoryRepositoryImpl(ref.watch(historyApiProvider)),
);

final getHistoryPageUseCaseProvider = Provider<GetHistoryPageUseCase>(
  (ref) => GetHistoryPageUseCase(ref.watch(historyRepositoryProvider)),
);
