import 'package:flutter/widgets.dart';

/// Accessibility switches of the glass design system (constitution 8.4).
class GlassAccessibility {
  const GlassAccessibility._();

  /// True when the user asked for high contrast or for less motion: glass
  /// surfaces then drop the blur and use an opaque, high-contrast fill.
  static bool reduceTransparency(BuildContext context) =>
      MediaQuery.highContrastOf(context) ||
      MediaQuery.disableAnimationsOf(context);

  /// True when animations should be skipped (press effects, transitions).
  static bool reduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// Apple HIG minimum hit target, in logical points.
  static const double minTapTarget = 44;
}
