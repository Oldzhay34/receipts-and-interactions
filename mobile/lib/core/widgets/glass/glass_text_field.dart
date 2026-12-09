import 'package:material_ui/material_ui.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';
import 'glass_surface.dart';

/// Text input on a glass surface. At least 44 pt high, label always visible
/// to screen readers, and the error text below the field.
class GlassTextField extends StatelessWidget {
  const GlassTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.icon,
    this.errorText,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final IconData? icon;
  final String? errorText;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;

  /// Keyboard behaviour: names use [TextCapitalization.words]; emails and
  /// passwords switch [autocorrect] and [enableSuggestions] off.
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final bool enableSuggestions;

  /// Trailing widget inside the field (e.g. the show / hide password button).
  /// Must be a 44 pt target itself.
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = GlassStyle.of(context);
    final error = errorText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GlassSurface(
          showShadow: false,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          borderRadius: BorderRadius.circular(style.radius * 0.7),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: GlassAccessibility.minTapTarget,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: TextField(
                controller: controller,
                enabled: enabled,
                obscureText: obscureText,
                keyboardType: keyboardType,
                textInputAction: textInputAction,
                autofillHints: autofillHints,
                textCapitalization: textCapitalization,
                autocorrect: autocorrect,
                enableSuggestions: enableSuggestions,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                decoration: InputDecoration(
                  labelText: label,
                  hintText: hint,
                  icon: icon == null ? null : Icon(icon, size: 20),
                  suffixIcon: suffix,
                  border: InputBorder.none,
                  isDense: false,
                ),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(left: 14, top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
