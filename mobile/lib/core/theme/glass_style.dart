import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Visual parameters of the glass design system, one set per brightness.
///
/// Registered as a [ThemeExtension] so every glass widget reads the same values
/// and light/dark themes switch them together. Widgets read it with
/// [GlassStyle.of].
@immutable
class GlassStyle extends ThemeExtension<GlassStyle> {
  const GlassStyle({
    required this.blurSigma,
    required this.fillColor,
    required this.fillOpacity,
    required this.borderColor,
    required this.shadowColor,
    required this.opaqueFill,
    required this.highContrastBorder,
    required this.radius,
    required this.backgroundGradient,
    required this.accent,
    required this.onAccent,
  });

  /// Gaussian blur sigma of the backdrop behind a glass surface.
  final double blurSigma;

  /// Tint laid over the blurred backdrop, and its opacity (0..1).
  final Color fillColor;
  final double fillOpacity;

  /// Thin light edge of a glass surface.
  final Color borderColor;
  final Color shadowColor;

  /// Opaque, high-contrast surface used when transparency is reduced.
  final Color opaqueFill;
  final Color highContrastBorder;

  /// Default corner radius of glass surfaces.
  final double radius;

  /// Soft coloured backdrop that makes the glass effect visible.
  final List<Color> backgroundGradient;

  /// Accent for primary actions and selected states, and the text on it.
  final Color accent;
  final Color onAccent;

  static const GlassStyle light = GlassStyle(
    blurSigma: 18,
    fillColor: Color(0xFFFFFFFF),
    fillOpacity: 0.55,
    borderColor: Color(0x99FFFFFF),
    shadowColor: Color(0x1F0F172A),
    opaqueFill: Color(0xFFFFFFFF),
    highContrastBorder: Color(0xFF1C1C1E),
    radius: 20,
    backgroundGradient: <Color>[
      Color(0xFFFDE2E4),
      Color(0xFFE2ECF9),
      Color(0xFFE3F4EA),
    ],
    accent: Color(0xFF0A66D8),
    onAccent: Color(0xFFFFFFFF),
  );

  static const GlassStyle dark = GlassStyle(
    blurSigma: 22,
    fillColor: Color(0xFF1C1C1E),
    fillOpacity: 0.50,
    borderColor: Color(0x33FFFFFF),
    shadowColor: Color(0x66000000),
    opaqueFill: Color(0xFF1C1C1E),
    highContrastBorder: Color(0xFFFFFFFF),
    radius: 20,
    backgroundGradient: <Color>[
      Color(0xFF2A1B3D),
      Color(0xFF11264A),
      Color(0xFF0F3B33),
    ],
    accent: Color(0xFF4C9AFF),
    onAccent: Color(0xFF00182F),
  );

  /// The style of the nearest [Theme]; falls back to the brightness default.
  static GlassStyle of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<GlassStyle>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  GlassStyle copyWith({
    double? blurSigma,
    Color? fillColor,
    double? fillOpacity,
    Color? borderColor,
    Color? shadowColor,
    Color? opaqueFill,
    Color? highContrastBorder,
    double? radius,
    List<Color>? backgroundGradient,
    Color? accent,
    Color? onAccent,
  }) {
    return GlassStyle(
      blurSigma: blurSigma ?? this.blurSigma,
      fillColor: fillColor ?? this.fillColor,
      fillOpacity: fillOpacity ?? this.fillOpacity,
      borderColor: borderColor ?? this.borderColor,
      shadowColor: shadowColor ?? this.shadowColor,
      opaqueFill: opaqueFill ?? this.opaqueFill,
      highContrastBorder: highContrastBorder ?? this.highContrastBorder,
      radius: radius ?? this.radius,
      backgroundGradient: backgroundGradient ?? this.backgroundGradient,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
    );
  }

  @override
  GlassStyle lerp(covariant ThemeExtension<GlassStyle>? other, double t) {
    if (other is! GlassStyle) return this;
    final gradient = <Color>[
      for (var i = 0; i < backgroundGradient.length; i++)
        Color.lerp(
          backgroundGradient[i],
          other.backgroundGradient[i % other.backgroundGradient.length],
          t,
        )!,
    ];
    return GlassStyle(
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
      fillColor: Color.lerp(fillColor, other.fillColor, t)!,
      fillOpacity: lerpDouble(fillOpacity, other.fillOpacity, t)!,
      borderColor: Color.lerp(borderColor, other.borderColor, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      opaqueFill: Color.lerp(opaqueFill, other.opaqueFill, t)!,
      highContrastBorder:
          Color.lerp(highContrastBorder, other.highContrastBorder, t)!,
      radius: lerpDouble(radius, other.radius, t)!,
      backgroundGradient: gradient,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
    );
  }
}
