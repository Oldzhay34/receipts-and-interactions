// Login / register screens: password visibility, keyboard behaviour,
// loading and error states.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:food_recsys/core/providers.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';
import 'package:food_recsys/features/auth/auth_providers.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/presentation/pages/login_page.dart';
import 'package:food_recsys/features/auth/presentation/pages/register_page.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  FakeAuthRepository repository,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
        authRepositoryProvider.overrideWithValue(repository),
      ],
      child: testApp(page),
    ),
  );
  await tester.pumpAndSettle();
}

TextField _field(WidgetTester tester, int index) =>
    tester.widget<TextField>(find.byType(TextField).at(index));

void main() {
  group('password visibility', () {
    testWidgets('hidden by default; the button reveals and hides it',
        (tester) async {
      await _pump(tester, const LoginPage(), FakeAuthRepository());
      expect(_field(tester, 1).obscureText, isTrue);

      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(_field(tester, 1).obscureText, isFalse);
      expect(find.byTooltip('Hide password'), findsOneWidget);

      await tester.tap(find.byTooltip('Hide password'));
      await tester.pump();
      expect(_field(tester, 1).obscureText, isTrue);
    });

    testWidgets('the toggle is at least a 44 pt target', (tester) async {
      await _pump(tester, const LoginPage(), FakeAuthRepository());
      final size = tester.getSize(find.byType(IconButton));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('typed text survives toggling', (tester) async {
      await _pump(tester, const LoginPage(), FakeAuthRepository());
      await tester.enterText(find.byType(TextField).at(1), 'secret-123');
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.text('secret-123'), findsOneWidget);
    });
  });

  group('keyboard behaviour', () {
    testWidgets('login: email -> next, password -> done, autofill hints',
        (tester) async {
      await _pump(tester, const LoginPage(), FakeAuthRepository());
      final email = _field(tester, 0);
      final password = _field(tester, 1);

      expect(email.keyboardType, TextInputType.emailAddress);
      expect(email.textInputAction, TextInputAction.next);
      expect(email.autocorrect, isFalse);
      expect(email.enableSuggestions, isFalse);
      expect(email.autofillHints, contains(AutofillHints.email));

      expect(password.textInputAction, TextInputAction.done);
      expect(password.autocorrect, isFalse);
      expect(password.enableSuggestions, isFalse);
      expect(password.autofillHints, contains(AutofillHints.password));
    });

    testWidgets('register: name capitalised, new-password hint, done on last',
        (tester) async {
      await _pump(tester, const RegisterPage(), FakeAuthRepository());
      final name = _field(tester, 0);
      final email = _field(tester, 1);
      final password = _field(tester, 2);

      expect(name.textCapitalization, TextCapitalization.words);
      expect(name.keyboardType, TextInputType.name);
      expect(name.textInputAction, TextInputAction.next);
      expect(email.keyboardType, TextInputType.emailAddress);
      expect(email.textInputAction, TextInputAction.next);
      expect(password.textInputAction, TextInputAction.done);
      expect(password.autofillHints, contains(AutofillHints.newPassword));
      expect(password.obscureText, isTrue);
    });

    testWidgets('"done" on the password field submits the form',
        (tester) async {
      final repo = FakeAuthRepository();
      await _pump(tester, const LoginPage(), repo);
      await tester.enterText(find.byType(TextField).at(0), 'ada@example.com');
      await tester.enterText(find.byType(TextField).at(1), 'wrong');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('invalid credentials'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('login: loading disables the fields and shows a spinner',
        (tester) async {
      final gate = Completer<void>();
      final repo = FakeAuthRepository()..loginGate = gate.future;
      await _pump(tester, const LoginPage(), repo);
      await tester.enterText(find.byType(TextField).at(0), 'ada@example.com');
      await tester.enterText(find.byType(TextField).at(1), 'correct-horse');
      await tester.tap(find.text('Sign in'));
      await tester.pump();

      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(_field(tester, 0).enabled, isFalse);
      expect(_field(tester, 1).enabled, isFalse);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
    });

    testWidgets('register: password shorter than 8 is a field error',
        (tester) async {
      final repo = FakeAuthRepository();
      await _pump(tester, const RegisterPage(), repo);
      await tester.enterText(find.byType(TextField).at(0), 'Ada');
      await tester.enterText(find.byType(TextField).at(1), 'ada@example.com');
      await tester.enterText(find.byType(TextField).at(2), 'short');
      await tester.tap(find.widgetWithText(GlassButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      expect(repo.registerCalls, 0);
    });

    testWidgets('register: taken email is shown under the email field',
        (tester) async {
      final repo = FakeAuthRepository()
        ..registerError = const AuthFailure(
          AuthFailureKind.emailTaken,
          'This email is already registered.',
        );
      await _pump(tester, const RegisterPage(), repo);
      await tester.enterText(find.byType(TextField).at(0), 'Ada');
      await tester.enterText(find.byType(TextField).at(1), 'ada@example.com');
      await tester.enterText(find.byType(TextField).at(2), 'long-enough-1');
      await tester.tap(find.widgetWithText(GlassButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('This email is already registered.'), findsOneWidget);
    });
  });
}
