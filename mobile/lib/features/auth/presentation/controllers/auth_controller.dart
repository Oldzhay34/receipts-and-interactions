import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth_providers.dart';
import '../../domain/entities/app_user.dart';

/// Session state of the app: loading (restoring), null (signed out) or the
/// signed-in user. The router guard listens to it.
final authControllerProvider =
    AsyncNotifierProvider<AuthController, AppUser?>(AuthController.new);

class AuthController extends AsyncNotifier<AppUser?> {
  @override
  Future<AppUser?> build() => ref.read(restoreSessionUseCaseProvider).call();

  /// Signs in; throws `AuthFailure` (the session state is left unchanged).
  Future<void> login({required String email, required String password}) async {
    final user = await ref
        .read(loginUseCaseProvider)
        .call(email: email, password: password);
    state = AsyncData<AppUser?>(user);
  }

  /// Creates the account and signs in; throws `AuthFailure`.
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final user = await ref.read(registerUseCaseProvider).call(
          email: email,
          password: password,
          displayName: displayName,
        );
    state = AsyncData<AppUser?>(user);
  }

  Future<void> logout() async {
    await ref.read(logoutUseCaseProvider).call();
    state = const AsyncData<AppUser?>(null);
  }

  /// Deletes the account on the server; throws `AuthFailure` (the user then
  /// stays signed in).
  Future<void> deleteAccount() async {
    await ref.read(deleteAccountUseCaseProvider).call();
    state = const AsyncData<AppUser?>(null);
  }

  /// Called by the network layer when the refresh token is rejected.
  void sessionExpired() {
    if (state.valueOrNull != null) state = const AsyncData<AppUser?>(null);
  }
}
