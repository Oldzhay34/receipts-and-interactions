// The signed-in layout: four tabs, the right one selected, each opening its
// own screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/app/app.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:food_recsys/features/favorites/favorites_providers.dart';
import 'package:food_recsys/features/history/history_providers.dart';
import 'package:food_recsys/features/recommendation/presentation/pages/recommendation_page.dart';
import 'package:food_recsys/features/favorites/presentation/pages/favorites_page.dart';
import 'package:food_recsys/features/history/presentation/pages/history_page.dart';
import 'package:food_recsys/features/account/presentation/pages/account_page.dart';

import '../helpers/container.dart';
import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_library_repositories.dart';
import '../helpers/pump_reco_app.dart';

void main() {
  testWidgets('tabs: Discover, Favorites, History, Account', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...authOverrides(FakeAuthRepository(signedIn: testUser)),
          historyRepositoryProvider.overrideWithValue(
            FakeHistoryRepository(historyEntries(2)),
          ),
          favoritesListRepositoryProvider.overrideWithValue(
            FakeFavoritesListRepository(favoriteEntries(2)),
          ),
        ],
        child: const FoodRecsysApp(),
      ),
    );
    await tester.pumpAndSettle();

    final bar = find.byType(GlassNavBar);
    Finder tab(String label) =>
        find.descendant(of: bar, matching: find.text(label));
    for (final label in <String>['Discover', 'Favorites', 'History', 'Account']) {
      expect(tab(label), findsOneWidget, reason: label);
    }
    expect(find.byType(RecommendationPage), findsOneWidget);

    await tester.tap(tab('Favorites'));
    await settle(tester);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(FavoritesPage), findsOneWidget);
    expect(find.text('Fav 0'), findsOneWidget);

    await tester.tap(tab('History'));
    await settle(tester);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(HistoryPage), findsOneWidget);
    expect(find.text('Recipe 0'), findsOneWidget);

    await tester.tap(tab('Account'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(AccountPage), findsOneWidget);
  });
}
