import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/domain/entities/auth_failure.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';

/// The account action that is running.
enum AccountAction { signOut, deleteAccount }

/// State of the account page: which action is running and the last failure.
@immutable
class AccountState {
  const AccountState({this.busy, this.failure});

  /// The running action, or null when idle.
  final AccountAction? busy;

  /// User-facing error of the last failed action.
  final String? failure;

  bool get isBusy => busy != null;
}

final accountControllerProvider =
    NotifierProvider.autoDispose<AccountController, AccountState>(
  AccountController.new,
);

/// Sign-out and in-app account deletion (constitution 8.5) on top of the
/// session in [AuthController]. One action at a time: a second tap while one
/// is running is ignored.
class AccountController extends AutoDisposeNotifier<AccountState> {
  @override
  AccountState build() => const AccountState();

  Future<void> signOut() => _run(
        AccountAction.signOut,
        () => ref.read(authControllerProvider.notifier).logout(),
      );

  /// Deletes the account on the server. On failure the user stays signed in
  /// and [AccountState.failure] explains why.
  Future<void> deleteAccount() => _run(
        AccountAction.deleteAccount,
        () => ref.read(authControllerProvider.notifier).deleteAccount(),
      );

  Future<void> _run(AccountAction action, Future<void> Function() body) async {
    if (state.isBusy) return;
    state = AccountState(busy: action);
    try {
      await body();
      // Success ends the session and the router leaves this page, so the
      // state is not touched again.
    } on AuthFailure catch (failure) {
      state = AccountState(failure: failure.message);
    } on Object {
      // Anything else (e.g. the device's secure storage failing while the
      // session is cleared) must not leave the page busy with locked buttons.
      state = const AccountState(
        failure: 'Something went wrong. Please try again.',
      );
    }
  }
}
