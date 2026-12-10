// HIG evidence for HIG_CHECKLIST.md on the new screens: tap targets,
// Dynamic Type at the largest size, safe area / landscape, light and dark,
// reduced transparency, and the number of blurred surfaces.

import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/app/app_shell.dart';
import 'package:food_recsys/core/router/app_router.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';
import 'package:food_recsys/core/widgets/recipe_row.dart';
import 'package:food_recsys/features/favorites/presentation/pages/favorites_page.dart';
import 'package:food_recsys/features/history/presentation/pages/history_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_library_repositories.dart';
import '../../helpers/pump_library_app.dart';
import '../../helpers/pump_reco_app.dart';

/// The page inside the real signed-in layout (gradient, safe area, tab bar).
Widget _shell(String location, Widget page) =>
    AppShell(location: location, child: page);

int _blurs() => find.byType(BackdropFilter).evaluate().length;

void main() {
  group('tap targets are at least 44 x 44 pt', () {
    testWidgets('favourite remove button and rows', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpLibraryApp(
        tester,
        page: const FavoritesPage(),
        favorites: FakeFavoritesListRepository(favoriteEntries(2)),
      );
      await settle(tester);

      final heart = tester.getSemantics(
        find.bySemanticsLabel('Remove Fav 0 from favorites'),
      );
      expect(heart.rect.width, greaterThanOrEqualTo(44));
      expect(heart.rect.height, greaterThanOrEqualTo(44));
      final row = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Fav 0\.')),
      );
      expect(row.rect.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('history rows', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpLibraryApp(
        tester,
        page: const HistoryPage(),
        history: FakeHistoryRepository(historyEntries(2)),
      );
      await settle(tester);

      final row = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Recipe 0\.')),
      );
      expect(row.rect.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });
  });

  group('Dynamic Type at the largest size (3x)', () {
    for (final brightness in Brightness.values) {
      testWidgets('history, ${brightness.name}', (tester) async {
        await pumpLibraryApp(
          tester,
          page: const HistoryPage(),
          history: FakeHistoryRepository(historyEntries(3)),
          size: const Size(360, 8000),
          textScale: 3,
          brightness: brightness,
        );
        await settle(tester);

        expect(find.text('Recipe 0'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'no overflow');
      });

      testWidgets('favorites, ${brightness.name}', (tester) async {
        await pumpLibraryApp(
          tester,
          page: const FavoritesPage(),
          favorites: FakeFavoritesListRepository(favoriteEntries(3)),
          size: const Size(360, 8000),
          textScale: 3,
          brightness: brightness,
        );
        await settle(tester);

        expect(find.text('Fav 0'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'no overflow');
      });
    }

    testWidgets('the tab bar labels still fit (growth is capped)', (tester) async {
      await pumpLibraryApp(
        tester,
        page: const SizedBox.shrink(),
        size: const Size(360, 700),
        textScale: 3,
        wrap: (page) => _shell(AppRoutes.favorites, page),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'no overflow');
      final label = tester.widget<Text>(
        find.descendant(
          of: find.byType(GlassNavBar),
          matching: find.text('Favorites'),
        ),
      );
      final scaler = MediaQuery.textScalerOf(
        tester.element(find.descendant(
          of: find.byType(GlassNavBar),
          matching: find.text('Favorites'),
        )),
      );
      expect(label.maxLines, 1);
      expect(scaler.scale(10), lessThanOrEqualTo(10 * glassNavLabelMaxScale + 0.001));
    });
  });

  group('safe area', () {
    testWidgets('landscape with notch insets keeps content out of them', (
      tester,
    ) async {
      await pumpLibraryApp(
        tester,
        page: const HistoryPage(),
        history: FakeHistoryRepository(historyEntries(2)),
        size: const Size(844, 390),
        padding: const EdgeInsets.only(left: 47, right: 47, bottom: 21),
        wrap: (page) => _shell(AppRoutes.history, page),
      );
      await settle(tester);

      final title = find.descendant(
        of: find.byType(HistoryPage),
        matching: find.text('History'),
      );
      expect(tester.getTopLeft(title).dx, greaterThanOrEqualTo(47));
      final row = find.byType(RecipeRow).first;
      expect(tester.getTopLeft(row).dx, greaterThanOrEqualTo(47));
      expect(tester.getTopRight(row).dx, lessThanOrEqualTo(844 - 47));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the tab bar sits above the home indicator', (tester) async {
      await pumpLibraryApp(
        tester,
        page: const SizedBox.shrink(),
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 47, bottom: 34),
        wrap: (page) => _shell(AppRoutes.history, page),
      );
      await tester.pump();

      final bar = tester.getRect(
        find.descendant(
          of: find.byType(GlassNavBar),
          matching: find.byType(GlassSurface),
        ),
      );
      expect(bar.bottom, lessThanOrEqualTo(844 - 34));
    });

    testWidgets('the list ends with room for the floating tab bar', (
      tester,
    ) async {
      await pumpLibraryApp(
        tester,
        page: const HistoryPage(),
        history: FakeHistoryRepository(historyEntries(3)),
        size: const Size(390, 844),
        wrap: (page) => _shell(AppRoutes.history, page),
      );
      await settle(tester);

      final list = tester.widget<ListView>(find.byType(ListView));
      final padding = list.padding! as EdgeInsets;
      expect(padding.bottom, greaterThanOrEqualTo(100));
    });
  });

  group('transparency', () {
    for (final reduced in <String>['highContrast', 'disableAnimations']) {
      testWidgets('no blur at all with $reduced', (tester) async {
        await pumpLibraryApp(
          tester,
          page: const HistoryPage(),
          history: FakeHistoryRepository(historyEntries(5)),
          highContrast: reduced == 'highContrast',
          disableAnimations: reduced == 'disableAnimations',
          wrap: (page) => _shell(AppRoutes.history, page),
        );
        await settle(tester);

        expect(_blurs(), 0);
        expect(find.text('Recipe 0'), findsOneWidget);
      });
    }
  });

  group('blurred surfaces (BackdropFilter)', () {
    testWidgets('a list screen blurs only the tab bar, however long the list', (
      tester,
    ) async {
      await pumpLibraryApp(
        tester,
        page: const HistoryPage(),
        history: FakeHistoryRepository(historyEntries(1)),
        wrap: (page) => _shell(AppRoutes.history, page),
      );
      await settle(tester);
      final short = _blurs();

      await pumpLibraryApp(
        tester,
        page: const HistoryPage(),
        history: FakeHistoryRepository(historyEntries(20)),
        wrap: (page) => _shell(AppRoutes.history, page),
      );
      await settle(tester);
      final long = _blurs();

      expect(long, short, reason: 'rows must not add blur layers');
      expect(long, lessThanOrEqualTo(1), reason: 'only the tab bar');
    });

    testWidgets('the favourites screen blurs only the tab bar', (tester) async {
      await pumpLibraryApp(
        tester,
        page: const FavoritesPage(),
        favorites: FakeFavoritesListRepository(favoriteEntries(20)),
        wrap: (page) => _shell(AppRoutes.favorites, page),
      );
      await settle(tester);

      expect(_blurs(), lessThanOrEqualTo(1));
    });
  });
}
