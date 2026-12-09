// Account screen: profile info, sign out, confirmed account deletion.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/providers.dart';
import 'package:food_recsys/core/storage/token_store.dart';
import 'package:food_recsys/features/account/presentation/pages/account_page.dart';
import 'package:food_recsys/features/auth/auth_providers.dart';
import 'package:food_recsys/features/auth/domain/entities/auth_failure.dart';
import 'package:food_recsys/features/auth/presentation/controllers/auth_controller.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/test_app.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeAuthRepository repository,
) async {
  final container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
      authRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authControllerProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: testApp(const AccountPage()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Lets dialog / route animations finish. `pumpAndSettle` cannot be used while
/// a button spinner (CupertinoActivityIndicator) is on screen: it animates
/// forever. After a successful action the page keeps the spinner because the
/// router (absent in these tests) would leave the page.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('shows name, email and the member-since date', (tester) async {
    await _pump(tester, FakeAuthRepository(signedIn: testUser));
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(find.text('Member since 2026-12-01'), findsOneWidget);
  });

  testWidgets('sign out ends the session', (tester) async {
    final repo = FakeAuthRepository(signedIn: testUser);
    final container = await _pump(tester, repo);
    await tester.tap(find.text('Sign out'));
    await _settle(tester);
    expect(repo.logoutCalls, 1);
    expect(container.read(authControllerProvider).valueOrNull, isNull);
  });

  testWidgets('delete asks first; Cancel deletes nothing', (tester) async {
    final repo = FakeAuthRepository(signedIn: testUser);
    final container = await _pump(tester, repo);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.text('Delete account?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(repo.deleteCalls, 0);
    expect(container.read(authControllerProvider).valueOrNull, testUser);
  });

  testWidgets('confirming deletes the account and ends the session',
      (tester) async {
    final repo = FakeAuthRepository(signedIn: testUser);
    final container = await _pump(tester, repo);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await _settle(tester);

    expect(repo.deleteCalls, 1);
    expect(container.read(authControllerProvider).valueOrNull, isNull);
  });

  testWidgets('while deleting: spinner, both buttons disabled', (tester) async {
    final gate = Completer<void>();
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteGate = gate.future;
    await _pump(tester, repo);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await _settle(tester);

    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    // Further taps are ignored while the request runs.
    await tester.tap(find.text('Sign out'), warnIfMissed: false);
    await tester.tap(find.text('Delete account'), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(repo.logoutCalls, 0);

    gate.complete();
    await _settle(tester);
    expect(repo.deleteCalls, 1);
  });

  testWidgets('failed deletion: error shown, still signed in, usable again',
      (tester) async {
    final repo = FakeAuthRepository(signedIn: testUser)
      ..deleteError = const AuthFailure(
        AuthFailureKind.network,
        'Could not reach the server',
      );
    final container = await _pump(tester, repo);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Could not reach the server'), findsOneWidget);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(container.read(authControllerProvider).valueOrNull, testUser);

    // The user can try again.
    repo.deleteError = null;
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    expect(repo.deleteCalls, 2);
    expect(container.read(authControllerProvider).valueOrNull, isNull);
  });
}
