// Session notifier and use cases on a fake repository.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';

Matcher _kind(AuthFailureKind kind) =>
    throwsA(isA<AuthFailure>().having((f) => f.kind, 'kind', kind));

void main() {
  test('no stored session: signed out', () async {
    final c = await authContainer(FakeAuthRepository());
    expect(await c.read(authControllerProvider.future), isNull);
  });

  test('stored session: restored on start', () async {
    final c = await authContainer(FakeAuthRepository(signedIn: testUser));
    expect(await c.read(authControllerProvider.future), testUser);
  });

  test('login: bad input is rejected before the repository', () async {
    final c = await authContainer(FakeAuthRepository());
    await c.read(authControllerProvider.future);
    await expectLater(
      c.read(authControllerProvider.notifier).login(email: 'nope', password: 'x'),
      _kind(AuthFailureKind.invalidInput),
    );
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });

  test('login: wrong password leaves the session unchanged', () async {
    final c = await authContainer(FakeAuthRepository());
    await c.read(authControllerProvider.future);
    await expectLater(
      c.read(authControllerProvider.notifier).login(
            email: 'ada@example.com',
            password: 'wrong',
          ),
      _kind(AuthFailureKind.invalidCredentials),
    );
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });

  test('register -> signed in; logout -> signed out', () async {
    final repo = FakeAuthRepository();
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    final auth = c.read(authControllerProvider.notifier);
    await auth.register(
      email: 'ada@example.com',
      password: 'long-enough-1',
      displayName: 'Ada',
    );
    expect(c.read(authControllerProvider).valueOrNull, testUser);
    await auth.logout();
    expect(c.read(authControllerProvider).valueOrNull, isNull);
    expect(repo.logoutCalls, 1);
  });

  test('deleteAccount success ends the session', () async {
    final repo = FakeAuthRepository(signedIn: testUser);
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    await c.read(authControllerProvider.notifier).deleteAccount();
    expect(c.read(authControllerProvider).valueOrNull, isNull);
    expect(repo.deleteCalls, 1);
  });

  test('deleteAccount failure keeps the user signed in', () async {
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteError = const AuthFailure(AuthFailureKind.network, 'offline');
    final c = await authContainer(repo);
    await c.read(authControllerProvider.future);
    await expectLater(
      c.read(authControllerProvider.notifier).deleteAccount(),
      _kind(AuthFailureKind.network),
    );
    expect(c.read(authControllerProvider).valueOrNull, testUser);
  });

  test('sessionExpired signs out, and is a no-op when already signed out',
      () async {
    final c = await authContainer(FakeAuthRepository(signedIn: testUser));
    await c.read(authControllerProvider.future);
    final auth = c.read(authControllerProvider.notifier)..sessionExpired();
    expect(c.read(authControllerProvider).valueOrNull, isNull);
    auth.sessionExpired();
    expect(c.read(authControllerProvider).hasError, isFalse);
  });
}
