// Login / register form notifiers: validation, submit, error mapping.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_form_controller.dart';

import '../../helpers/container.dart';
import '../../helpers/fake_auth_repository.dart';

void main() {
  group('login form', () {
    test('empty fields: errors for both, no request, not submitting', () async {
      final repo = FakeAuthRepository();
      final c = await authContainer(repo);
      await c.read(loginFormProvider.notifier).submit();
      final s = c.read(loginFormProvider);
      expect(s.fieldErrors.keys, containsAll(<String>['email', 'password']));
      expect(s.submitting, isFalse);
      expect(c.read(authControllerProvider).valueOrNull, isNull);
    });

    test('typing clears only the error of that field', () async {
      final c = await authContainer(FakeAuthRepository());
      final form = c.read(loginFormProvider.notifier);
      await form.submit();
      form.setEmail('ada@example.com');
      final s = c.read(loginFormProvider);
      expect(s.fieldErrors.containsKey('email'), isFalse);
      expect(s.fieldErrors.containsKey('password'), isTrue);
    });

    test('wrong password: server message in failure, form usable again',
        () async {
      final c = await authContainer(FakeAuthRepository());
      final form = c.read(loginFormProvider.notifier)
        ..setEmail('ada@example.com')
        ..setPassword('wrong');
      await form.submit();
      final s = c.read(loginFormProvider);
      expect(s.failure, 'invalid credentials');
      expect(s.submitting, isFalse);
      expect(c.read(authControllerProvider).valueOrNull, isNull);
    });

    test('correct password: the session becomes the signed-in user', () async {
      final c = await authContainer(FakeAuthRepository());
      final form = c.read(loginFormProvider.notifier)
        ..setEmail('ada@example.com')
        ..setPassword('correct-horse');
      await form.submit();
      expect(c.read(authControllerProvider).valueOrNull, testUser);
      expect(c.read(loginFormProvider).failure, isNull);
    });
  });

  group('register form', () {
    test('short password and empty name are field errors', () async {
      final repo = FakeAuthRepository();
      final c = await authContainer(repo);
      final form = c.read(registerFormProvider.notifier)
        ..setEmail('ada@example.com')
        ..setPassword('short');
      await form.submit();
      final s = c.read(registerFormProvider);
      expect(s.fieldErrors.keys, containsAll(<String>['displayName', 'password']));
      expect(s.fieldErrors.containsKey('email'), isFalse);
      expect(repo.registerCalls, 0);
    });

    test('valid input registers and signs in', () async {
      final repo = FakeAuthRepository();
      final c = await authContainer(repo);
      final form = c.read(registerFormProvider.notifier)
        ..setDisplayName('Ada')
        ..setEmail('ada@example.com')
        ..setPassword('long-enough-1');
      await form.submit();
      expect(repo.registerCalls, 1);
      expect(c.read(authControllerProvider).valueOrNull, testUser);
    });

    test('email already registered is shown on the email field', () async {
      final repo = FakeAuthRepository()
        ..registerError = const AuthFailure(
          AuthFailureKind.emailTaken,
          'Email already registered',
        );
      final c = await authContainer(repo);
      final form = c.read(registerFormProvider.notifier)
        ..setDisplayName('Ada')
        ..setEmail('ada@example.com')
        ..setPassword('long-enough-1');
      await form.submit();
      final s = c.read(registerFormProvider);
      expect(s.fieldErrors['email'], 'Email already registered');
      expect(s.failure, isNull);
      expect(s.submitting, isFalse);
    });

    test('other failures (network) go above the button', () async {
      final repo = FakeAuthRepository()
        ..registerError = const AuthFailure(
          AuthFailureKind.network,
          'No connection',
        );
      final c = await authContainer(repo);
      final form = c.read(registerFormProvider.notifier)
        ..setDisplayName('Ada')
        ..setEmail('ada@example.com')
        ..setPassword('long-enough-1');
      await form.submit();
      expect(c.read(registerFormProvider).failure, 'No connection');
    });
  });

  test('unexpected error on sign in: form is usable again', () async {
    final repo = FakeAuthRepository()
      ..loginError = StateError('secure storage unavailable');
    final c = await authContainer(repo);
    final form = c.read(loginFormProvider.notifier)
      ..setEmail('ada@example.com')
      ..setPassword('correct-horse');
    await form.submit();
    final s = c.read(loginFormProvider);
    expect(s.submitting, isFalse);
    expect(s.failure, 'Something went wrong. Please try again.');
    expect(c.read(authControllerProvider).valueOrNull, isNull);
  });
}
