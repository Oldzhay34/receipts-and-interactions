import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/state_views.dart';
import 'package:food_recsys/features/favorites/presentation/pages/favorites_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_library_repositories.dart';
import '../../helpers/pump_library_app.dart';
import '../../helpers/pump_reco_app.dart';

void main() {
  testWidgets('lists the favourites', (tester) async {
    await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: FakeFavoritesListRepository(favoriteEntries(3)),
    );
    await settle(tester);

    expect(find.text('Favorites'), findsOneWidget);
    expect(find.text('Fav 0'), findsOneWidget);
    expect(find.text('Fav 2'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));
  });

  testWidgets('tapping a row opens the recipe', (tester) async {
    final harness = await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: FakeFavoritesListRepository(favoriteEntries(3)),
    );
    await settle(tester);

    await tester.tap(find.text('Fav 1'));
    await tester.pumpAndSettle();

    expect(find.text('detail 201'), findsOneWidget);
    expect(harness.lastArgs?.name, 'Fav 1');
  });

  testWidgets('the heart removes the favourite at once', (tester) async {
    final repository = FakeFavoritesListRepository(favoriteEntries(3));
    await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: repository,
    );
    await settle(tester);

    await tester.tap(find.byIcon(Icons.favorite_rounded).at(1));
    await settle(tester);

    expect(find.text('Fav 1'), findsNothing);
    expect(find.text('Fav 0'), findsOneWidget);
    expect(repository.removed, <int>[201]);
  });

  testWidgets('a refused removal brings the row back and says so', (
    tester,
  ) async {
    final repository = FakeFavoritesListRepository(favoriteEntries(3))
      ..removeError = StateError('boom');
    await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: repository,
    );
    await settle(tester);

    await tester.tap(find.byIcon(Icons.favorite_rounded).at(1));
    await settle(tester);

    expect(find.text('Fav 1'), findsOneWidget);
    expect(
      find.text('Could not remove the favorite. It was put back.'),
      findsOneWidget,
    );
  });

  testWidgets('removing the last favourite shows the empty state', (
    tester,
  ) async {
    await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: FakeFavoritesListRepository(favoriteEntries(1)),
    );
    await settle(tester);

    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await settle(tester);

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('No favorites yet'), findsOneWidget);
  });

  testWidgets('the remove button is announced with the recipe name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpLibraryApp(
      tester,
      page: const FavoritesPage(),
      favorites: FakeFavoritesListRepository(favoriteEntries(2)),
    );
    await settle(tester);

    expect(
      find.bySemanticsLabel('Remove Fav 0 from favorites'),
      findsOneWidget,
    );
    handle.dispose();
  });
}
