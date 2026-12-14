// App-level flows with a fake repository: the router guard, sign-in,
// sign-out and in-app account deletion.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/app/app.dart';
import 'package:food_recsys/core/providers.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/core/widgets/brand/whatsin_logo.dart';
import 'package:food_recsys/features/auth/auth_providers.dart';
import 'package:food_recsys/features/auth/presentation/pages/login_page.dart';

import 'helpers/fake_auth_repository.dart';

Future<FakeAuthRepository> _pumpApp(
  WidgetTester tester, {
  bool signedIn = false,
}) async {
  final repository = FakeAuthRepository(signedIn: signedIn ? testUser : null);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
        authRepositoryProvider.overrideWithValue(repository),
      ],
      child: const FoodRecsysApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  testWidgets('signed out: the guard shows the login page', (tester) async {
    await _pumpApp(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.byType(WhatsInLogo), findsOneWidget);
    expect(find.bySemanticsLabel('WhatsIn'), findsOneWidget);
  });

  testWidgets('stored session: the guard opens the home tab', (tester) async {
    await _pumpApp(tester, signedIn: true);
    expect(find.text('What do you have?'), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('invalid input shows field errors without a request',
      (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });

  testWidgets('wrong password shows the server message', (tester) async {
    await _pumpApp(tester);
    await tester.enterText(find.byType(TextField).at(0), 'ada@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'wrong');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('invalid credentials'), findsOneWidget);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('sign in -> home, sign out -> login', (tester) async {
    await _pumpApp(tester);
    await tester.enterText(find.byType(TextField).at(0), 'ada@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'correct-horse');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('What do you have?'), findsOneWidget);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('ada@example.com'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('delete account asks first, then signs out', (tester) async {
    final repository = await _pumpApp(tester, signedIn: true);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 0);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 1);
    expect(find.byType(LoginPage), findsOneWidget);
  });
}
