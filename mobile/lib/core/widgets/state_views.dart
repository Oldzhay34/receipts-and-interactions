import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'glass/glass.dart';
import 'illustrations/empty_illustration.dart';

/// A centred spinner that screen readers announce as [label].
class LoadingState extends StatelessWidget {
  const LoadingState({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        // Semantics has no const constructor since Flutter 3.47.
        child: Semantics(
          label: label,
          liveRegion: true,
          child: const CupertinoActivityIndicator(radius: 14),
        ),
      ),
    );
  }
}

/// "Nothing here yet": a picture, a title and one explaining line.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.kind,
    required this.title,
    required this.message,
  });

  final EmptyIllustrationKind kind;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Semantics(
        container: true,
        liveRegion: true,
        label: '$title. $message',
        child: ExcludeSemantics(
          child: Column(
            children: <Widget>[
              EmptyIllustration(kind: kind),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An error message with a "Try again" button.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          const SizedBox(height: 16),
          GlassButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            variant: GlassButtonVariant.secondary,
            expand: true,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
