import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/theme/glass_style.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';

import '../../../helpers/test_app.dart';

BoxDecoration _surfaceDecoration(WidgetTester tester) {
  // The fill + border box of the outermost surface.
  return tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(GlassSurface).first,
          matching: find.byType(DecoratedBox),
        ),
      )
      .map((box) => box.decoration)
      .whereType<BoxDecoration>()
      .firstWhere((decoration) => decoration.border != null);
}

void main() {
  testWidgets('blurs the backdrop and isolates repaints', (tester) async {
    await tester.pumpWidget(testApp(const GlassSurface(child: Text('x'))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byType(BackdropFilter),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );
  });

  testWidgets('nested surfaces do not blur twice', (tester) async {
    await tester.pumpWidget(
      testApp(
        const GlassSurface(
          child: GlassSurface(child: GlassSurface(child: Text('x'))),
        ),
      ),
    );
    expect(find.byType(GlassSurface), findsNWidgets(3));
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  for (final setting in <String>['highContrast', 'disableAnimations']) {
    testWidgets('$setting: no blur, opaque high-contrast surface',
        (tester) async {
      await tester.pumpWidget(
        testApp(
          const GlassSurface(child: Text('x')),
          highContrast: setting == 'highContrast',
          disableAnimations: setting == 'disableAnimations',
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      final decoration = _surfaceDecoration(tester);
      expect(decoration.color, GlassStyle.light.opaqueFill);
      expect(decoration.color!.a, 1.0);
      final border = decoration.border! as Border;
      expect(border.top.color, GlassStyle.light.highContrastBorder);
    });
  }

  testWidgets('blur 0 disables the backdrop filter', (tester) async {
    await tester.pumpWidget(
      testApp(const GlassSurface(blurSigma: 0, child: Text('x'))),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('dark theme uses the dark glass tint', (tester) async {
    await tester.pumpWidget(
      testApp(
        const GlassSurface(child: Text('x')),
        brightness: Brightness.dark,
      ),
    );
    final decoration = _surfaceDecoration(tester);
    expect(
      decoration.color,
      GlassStyle.dark.fillColor.withValues(alpha: GlassStyle.dark.fillOpacity),
    );
  });

  testWidgets('background drops the gradient with reduced transparency',
      (tester) async {
    await tester.pumpWidget(testApp(const SizedBox(), highContrast: true));
    final backgrounds = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(GlassBackground),
        matching: find.byType(DecoratedBox),
      ),
    );
    final decoration = backgrounds.first.decoration as BoxDecoration;
    expect(decoration.gradient, isNull);
  });
}
