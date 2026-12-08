import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';
import 'glass_surface.dart';

enum GlassButtonVariant {
  /// Filled with the accent colour: the main action of a screen.
  primary,

  /// Glass surface: secondary actions.
  secondary,

  /// Red text for destructive actions (e.g. delete account).
  destructive,
}

/// Button of the glass design system.
///
/// At least 44x44 pt, button semantics, haptic feedback on tap, a press
/// effect that is skipped when animations are reduced, and a loading state.
/// A null [onPressed] (or [loading]) disables the button.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = GlassButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final GlassButtonVariant variant;
  final IconData? icon;
  final bool loading;

  /// Take the full available width.
  final bool expand;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final style = GlassStyle.of(context);
    final theme = Theme.of(context);
    final reduced = GlassAccessibility.reduceTransparency(context);
    final reduceMotion = GlassAccessibility.reduceMotion(context);

    final Color foreground = switch (widget.variant) {
      GlassButtonVariant.primary => style.onAccent,
      GlassButtonVariant.secondary => theme.colorScheme.onSurface,
      GlassButtonVariant.destructive => theme.colorScheme.error,
    };
    final textStyle = theme.textTheme.labelLarge?.copyWith(
      color: foreground,
      fontWeight: FontWeight.w600,
    );

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (widget.loading)
          CupertinoActivityIndicator(color: foreground)
        else if (widget.icon != null)
          Icon(widget.icon, size: 20, color: foreground),
        if (widget.loading || widget.icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            widget.label,
            style: textStyle,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );

    const padding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
    final Widget surface = widget.variant == GlassButtonVariant.primary
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: style.accent,
              borderRadius: BorderRadius.circular(style.radius),
              border: reduced
                  ? Border.all(color: style.highContrastBorder, width: 1.5)
                  : null,
            ),
            child: Padding(padding: padding, child: content),
          )
        : GlassSurface(
            padding: padding,
            showShadow: false,
            child: content,
          );

    final double opacity = !_enabled ? 0.45 : (_pressed ? 0.7 : 1.0);
    final Widget faded = reduceMotion
        ? Opacity(opacity: opacity, child: surface)
        : AnimatedOpacity(
            opacity: opacity,
            duration: const Duration(milliseconds: 120),
            child: surface,
          );

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      excludeSemantics: true,
      // The gesture detector's own semantics are excluded, so the screen
      // reader action is declared here.
      onTap: _enabled ? _handleTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: GlassAccessibility.minTapTarget,
          minHeight: GlassAccessibility.minTapTarget,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => _setPressed(true) : null,
          onTapCancel: _enabled ? () => _setPressed(false) : null,
          onTapUp: _enabled ? (_) => _setPressed(false) : null,
          onTap: _enabled ? _handleTap : null,
          child: Center(widthFactor: 1, heightFactor: 1, child: faded),
        ),
      ),
    );
  }
}
