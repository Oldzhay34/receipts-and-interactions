// Golden images of the design system.
//
// First run (and after an intended visual change):
//   flutter test --update-goldens test/goldens
// then LOOK at the PNGs in test/goldens/ before committing them. Goldens are
// rendered with the test font and depend on the platform that produced them;
// regenerate on the machine that runs the tests.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  final variants = <String, Widget Function()>{
    'light': () => testApp(const GlassGallery()),
    'dark': () => testApp(const GlassGallery(), brightness: Brightness.dark),
    'high_contrast': () => testApp(const GlassGallery(), highContrast: true),
    'dark_high_contrast': () => testApp(
          const GlassGallery(),
          brightness: Brightness.dark,
          highContrast: true,
        ),
  };

  for (final entry in variants.entries) {
    testWidgets('glass gallery (${entry.key})', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(entry.value());
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('glass_gallery_${entry.key}.png'),
      );
    });
  }
}
