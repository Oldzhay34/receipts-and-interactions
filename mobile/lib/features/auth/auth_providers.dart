import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'data/datasources/auth_api.dart';
import 'data/repositories/auth_repository_impl.dart';
import 'domain/repositories/auth_repository.dart';
import 'domain/usecases/auth_usecases.dart';
import 'presentation/controllers/auth_controller.dart';

/// Composition root of the auth feature: binds the domain interfaces to the
/// data implementations. Presentation code depends on the use cases only.

final tokenRefreshApiProvider = Provider<TokenRefreshApi>(
  (ref) => TokenRefreshApi(ref.watch(plainDioProvider)),
);

/// Dio with the bearer token and refresh-on-401. When the refresh fails the
/// session ends and the router sends the user to the login page.
final authenticatedDioProvider = Provider<Dio>((ref) {
  final refreshApi = ref.watch(tokenRefreshApiProvider);
  return ref.watch(apiClientFactoryProvider).authenticated(
        tokens: ref.watch(tokenStoreProvider),
        refresh: refreshApi.refresh,
        onSessionExpired: () =>
            ref.read(authControllerProvider.notifier).sessionExpired(),
      );
});

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(authenticatedDioProvider)),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(
    api: ref.watch(authApiProvider),
    tokens: ref.watch(tokenStoreProvider),
  ),
);

final loginUseCaseProvider = Provider<LoginUseCase>(
  (ref) => LoginUseCase(ref.watch(authRepositoryProvider)),
);
final registerUseCaseProvider = Provider<RegisterUseCase>(
  (ref) => RegisterUseCase(ref.watch(authRepositoryProvider)),
);
final restoreSessionUseCaseProvider = Provider<RestoreSessionUseCase>(
  (ref) => RestoreSessionUseCase(ref.watch(authRepositoryProvider)),
);
final logoutUseCaseProvider = Provider<LogoutUseCase>(
  (ref) => LogoutUseCase(ref.watch(authRepositoryProvider)),
);
final deleteAccountUseCaseProvider = Provider<DeleteAccountUseCase>(
  (ref) => DeleteAccountUseCase(ref.watch(authRepositoryProvider)),
);
