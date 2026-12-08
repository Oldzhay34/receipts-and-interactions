import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_style.dart';

/// Light and dark themes.
///
/// * Typography: no custom font family, so Flutter uses the platform font
///   (San Francisco on iOS) and Dynamic Type through `MediaQuery.textScaler`.
/// * Navigation: Cupertino page transitions on every platform.
/// * Touch targets: Material's padded tap target size (48 dp >= 44 pt).
class AppTheme {
  const AppTheme._();

  static const _transitions = PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    },
  );

  static ThemeData light() => _build(Brightness.light, GlassStyle.light);

  static ThemeData dark() => _build(Brightness.dark, GlassStyle.dark);

  static ThemeData _build(Brightness brightness, GlassStyle glass) {
    final scheme = ColorScheme.fromSeed(
      seedColor: glass.accent,
      brightness: brightness,
    ).copyWith(primary: glass.accent, onPrimary: glass.onAccent);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: _transitions,
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: glass.accent,
      ),
      extensions: <ThemeExtension<dynamic>>[glass],
    );
  }
}
