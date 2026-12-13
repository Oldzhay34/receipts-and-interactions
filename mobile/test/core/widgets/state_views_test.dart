import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/illustrations/empty_illustration.dart';
import 'package:food_recsys/core/widgets/state_views.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('empty state draws every picture in ${brightness.name} mode', (
      tester,
    ) async {
      for (final kind in EmptyIllustrationKind.values) {
        await tester.pumpWidget(
          testApp(
            EmptyState(kind: kind, title: 'Nothing', message: 'Come back later.'),
            brightness: brightness,
          ),
        );
        expect(find.byType(CustomPaint), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('the picture is hidden from screen readers; the text is read', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(
        const EmptyState(
          kind: EmptyIllustrationKind.favorites,
          title: 'No favorites yet',
          message: 'Tap the heart.',
        ),
      ),
    );

    expect(
      find.bySemanticsLabel('No favorites yet. Tap the heart.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(EmptyIllustration),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
    handle.dispose();
  });

  testWidgets('error state calls onRetry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      testApp(ErrorState(message: 'Offline', onRetry: () => retries++)),
    );

    await tester.tap(find.text('Try again'));

    expect(retries, 1);
    expect(find.text('Offline'), findsOneWidget);
  });
}
