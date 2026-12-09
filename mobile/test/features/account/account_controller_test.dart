// AccountController: sign-out / deletion, busy state, failures.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/account/presentation/controllers/account_controller.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';

void main() {
  test('starts idle', () async {
    final c = await authContainer(FakeAuthRepository(signedIn: testUser));
    expect(c.read(accountControllerProvider).isBusy, isFalse);
    expect(c.read(accountControllerProvider).failure, isNull);
  });

  test('signOut ends the session', () async {
    final repo = FakeAuthRepository(signedIn: testUser);
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    await c.read(accountControllerProvider.notifier).signOut();
    expect(repo.logoutCalls, 1);
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });

  test('deleteAccount: busy while running, then the session ends', () async {
    final gate = Completer<void>();
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteGate = gate.future;
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    // Keep the autoDispose notifier alive while the action runs.
    final sub = c.listen(accountControllerProvider, (_, __) {});
    addTearDown(sub.close);

    final running = c.read(accountControllerProvider.notifier).deleteAccount();
    await Future<void>.delayed(Duration.zero);
    expect(c.read(accountControllerProvider).busy, AccountAction.deleteAccount);

    gate.complete();
    await running;
    expect(repo.deleteCalls, 1);
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });

  test('a second tap while busy is ignored', () async {
    final gate = Completer<void>();
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteGate = gate.future;
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    final sub = c.listen(accountControllerProvider, (_, __) {});
    addTearDown(sub.close);

    final notifier = c.read(accountControllerProvider.notifier);
    final first = notifier.deleteAccount();
    await Future<void>.delayed(Duration.zero);
    await notifier.deleteAccount();
    await notifier.signOut();
    gate.complete();
    await first;
    expect(repo.deleteCalls, 1);
    expect(repo.logoutCalls, 0);
  });

  test('deleteAccount failure: message shown, still signed in, idle again',
      () async {
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteError = const AuthFailure(
        AuthFailureKind.network,
        'Could not reach the server',
      );
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    final sub = c.listen(accountControllerProvider, (_, __) {});
    addTearDown(sub.close);

    await c.read(accountControllerProvider.notifier).deleteAccount();
    final s = c.read(accountControllerProvider);
    expect(s.failure, 'Could not reach the server');
    expect(s.isBusy, isFalse);
    expect(c.read(authControllerProvider).valueOrNull, testUser);
  });

  test('unexpected error while signing out: message shown, not stuck busy',
      () async {
    final repo = FakeAuthRepository(signedIn: testUser)
      ..logoutError = StateError('secure storage unavailable');
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    final sub = c.listen(accountControllerProvider, (_, __) {});
    addTearDown(sub.close);

    await c.read(accountControllerProvider.notifier).signOut();
    final s = c.read(accountControllerProvider);
    expect(s.isBusy, isFalse);
    expect(s.failure, 'Something went wrong. Please try again.');
    expect(c.read(authControllerProvider).valueOrNull, testUser);

    // The buttons work again.
    repo.logoutError = null;
    await c.read(accountControllerProvider.notifier).signOut();
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });
}
