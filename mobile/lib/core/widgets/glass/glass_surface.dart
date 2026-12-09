import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';

/// The single glass primitive: blurred backdrop, translucent tint, thin light
/// border and a soft shadow. Every other glass widget is built from it.
///
/// * Blur is applied only by the OUTERMOST surface: a surface inside another
///   one (see [GlassSurface.isInsideGlass]) is tinted but not blurred again,
///   so blurs never nest.
/// * The surface is isolated in a [RepaintBoundary].
/// * When [GlassAccessibility.reduceTransparency] is true (high contrast or
///   reduced motion), there is no blur and the fill is opaque with a strong
///   border.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius,
    this.blurSigma,
    this.opacity,
    this.tint,
    this.showShadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Defaults to [GlassStyle.radius].
  final BorderRadius? borderRadius;

  /// Backdrop blur; defaults to [GlassStyle.blurSigma]. 0 disables the blur.
  final double? blurSigma;

  /// Tint opacity (0..1); defaults to [GlassStyle.fillOpacity].
  final double? opacity;

  /// Tint colour; defaults to [GlassStyle.fillColor].
  final Color? tint;

  final bool showShadow;

  /// Whether [context] is already inside a glass surface.
  static bool isInsideGlass(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassScope>() != null;

  @override
  Widget build(BuildContext context) {
    final style = GlassStyle.of(context);
    final reduced = GlassAccessibility.reduceTransparency(context);
    final nested = isInsideGlass(context);
    final radius = borderRadius ?? BorderRadius.circular(style.radius);
    final sigma = blurSigma ?? style.blurSigma;
    final fillOpacity = (opacity ?? style.fillOpacity).clamp(0.0, 1.0).toDouble();

    final decoration = BoxDecoration(
      color: reduced
          ? style.opaqueFill
          : (tint ?? style.fillColor).withValues(alpha: fillOpacity),
      borderRadius: radius,
      border: Border.all(
        color: reduced ? style.highContrastBorder : style.borderColor,
        width: reduced ? 1.5 : 1,
      ),
    );

    Widget body = DecoratedBox(
      decoration: decoration,
      child: Padding(
        padding: padding,
        child: _GlassScope(child: child),
      ),
    );

    if (!reduced && !nested && sigma > 0) {
      body = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: body,
        ),
      );
    }

    if (showShadow && !nested) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: style.shadowColor,
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: body,
      );
    }

    return RepaintBoundary(child: body);
  }
}

/// Marks the subtree of a [GlassSurface] (used to avoid nested blurs).
class _GlassScope extends InheritedWidget {
  const _GlassScope({required super.child});

  @override
  bool updateShouldNotify(_GlassScope oldWidget) => false;
}
