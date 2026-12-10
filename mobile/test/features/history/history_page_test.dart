import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/state_views.dart';
import 'package:food_recsys/features/history/domain/entities/history_failure.dart';
import 'package:food_recsys/features/history/presentation/pages/history_page.dart';

import '../../helpers/fake_library_repositories.dart';
import '../../helpers/pump_library_app.dart';
import '../../helpers/pump_reco_app.dart';

void main() {
  testWidgets('lists rated recipes with the stars the user gave', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: FakeHistoryRepository(historyEntries(3)),
    );
    await settle(tester);

    expect(find.text('History'), findsOneWidget);
    expect(find.text('Recipe 0'), findsOneWidget);
    expect(find.text('You rated 5 of 5'), findsOneWidget);
    expect(find.text('You rated 4 of 5'), findsOneWidget);
    expect(find.text('2026-12-01'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Recipe 0\. You rated 5 of 5\.')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('tapping a row opens the recipe with what the list knows', (
    tester,
  ) async {
    final harness = await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: FakeHistoryRepository(historyEntries(3)),
    );
    await settle(tester);

    await tester.tap(find.text('Recipe 1'));
    await tester.pumpAndSettle();

    expect(find.text('detail 101'), findsOneWidget);
    expect(harness.lastArgs?.name, 'Recipe 1');
    expect(harness.lastArgs?.userRating, 4);
  });

  testWidgets('a recipe that left the catalogue is shown but cannot open', (
    tester,
  ) async {
    await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: FakeHistoryRepository(historyEntries(2, nullRecipeAt: 1)),
    );
    await settle(tester);

    expect(find.text('Recipe no longer available'), findsOneWidget);
    await tester.tap(find.text('Recipe no longer available'));
    await tester.pumpAndSettle();
    expect(find.textContaining('detail'), findsNothing);
    expect(find.text('Recipe 0'), findsOneWidget);
  });

  testWidgets('empty history explains itself', (tester) async {
    await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: FakeHistoryRepository(historyEntries(0)),
    );
    await settle(tester);

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('Nothing rated yet'), findsOneWidget);
  });

  testWidgets('an error offers Try again, which loads the list', (
    tester,
  ) async {
    final repository = FakeHistoryRepository(historyEntries(2))
      ..error = const HistoryFailure(
        HistoryFailureKind.network,
        'Could not reach the server.',
      );
    await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: repository,
    );
    await settle(tester);
    expect(find.text('Could not reach the server.'), findsOneWidget);

    repository.error = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);

    expect(find.text('Recipe 0'), findsOneWidget);
    expect(find.text('Could not reach the server.'), findsNothing);
  });

  testWidgets('the next page loads when the end of the list is reached', (
    tester,
  ) async {
    final repository = FakeHistoryRepository(historyEntries(25));
    await pumpLibraryApp(
      tester,
      page: const HistoryPage(),
      history: repository,
      size: const Size(800, 600),
    );
    await settle(tester);
    expect(repository.offsets, <int>[0], reason: 'the end is not in view yet');

    await tester.fling(find.byType(ListView), const Offset(0, -6000), 5000);
    await settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 5000);
    await settle(tester);

    expect(repository.offsets, <int>[0, 20]);
    expect(find.text('Recipe 24'), findsOneWidget);
  });
}
