import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';

/// Password input with a show / hide button.
///
/// Only the visibility is state of this widget (view state); the text itself
/// lives in the form notifier. Autocorrect and suggestions stay off so that a
/// revealed password is never sent to the keyboard's dictionary.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    this.label = 'Password',
    this.hint,
    this.errorText,
    this.enabled = true,
    this.textInputAction = TextInputAction.done,
    this.autofillHints = const <String>[AutofillHints.password],
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String? hint;
  final String? errorText;
  final bool enabled;
  final TextInputAction textInputAction;
  final Iterable<String> autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return GlassTextField(
      label: widget.label,
      hint: widget.hint,
      icon: Icons.lock_outline_rounded,
      obscureText: !_visible,
      autocorrect: false,
      enableSuggestions: false,
      enabled: widget.enabled,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      errorText: widget.errorText,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      suffix: IconButton(
        tooltip: _visible ? 'Hide password' : 'Show password',
        icon: Icon(
          _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
        onPressed:
            widget.enabled ? () => setState(() => _visible = !_visible) : null,
      ),
    );
  }
}
