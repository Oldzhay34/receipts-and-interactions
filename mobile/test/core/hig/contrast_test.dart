// HIG / WCAG evidence for HIG_CHECKLIST.md: contrast of the text and accent
// colours over the glass surfaces, light and dark.

import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/theme/app_theme.dart';
import 'package:food_recsys/core/theme/glass_style.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2.x contrast ratio of two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('contrast() agrees with the WCAG reference values', () {
    expect(contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
    expect(contrast(const Color(0xFF777777), const Color(0xFFFFFFFF)), closeTo(4.48, 0.05));
  });

  for (final brightness in Brightness.values) {
    final theme = brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light();
    final glass = theme.extension<GlassStyle>()!;
    final scheme = theme.colorScheme;

    // Every spot of the page background and every glass surface drawn on it.
    final backgrounds = <String, Color>{
      for (var i = 0; i < glass.backgroundGradient.length; i++)
        'background ${i + 1}': glass.backgroundGradient[i],
      for (var i = 0; i < glass.backgroundGradient.length; i++)
        'glass on background ${i + 1}': Color.alphaBlend(
          glass.fillColor.withValues(alpha: glass.fillOpacity),
          glass.backgroundGradient[i],
        ),
      'opaque glass (reduced transparency)': glass.opaqueFill,
    };

    group('${brightness.name} theme', () {
      backgrounds.forEach((name, background) {
        test('body text reads at 4.5:1 on $name', () {
          expect(contrast(scheme.onSurface, background), greaterThanOrEqualTo(4.5));
          expect(
            contrast(scheme.onSurfaceVariant, background),
            greaterThanOrEqualTo(4.5),
          );
        });

        test('accent (icons, selected tab) reads at 3:1 on $name', () {
          expect(contrast(glass.accent, background), greaterThanOrEqualTo(3));
        });

        test('error colour (remove heart) reads at 3:1 on $name', () {
          expect(contrast(scheme.error, background), greaterThanOrEqualTo(3));
        });
      });

      test('text on the accent button reads at 4.5:1', () {
        expect(contrast(glass.onAccent, glass.accent), greaterThanOrEqualTo(4.5));
      });

      test('the high-contrast border stands out from the opaque fill', () {
        expect(
          contrast(glass.highContrastBorder, glass.opaqueFill),
          greaterThanOrEqualTo(7),
        );
      });
    });
  }
}
