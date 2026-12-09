import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../../auth/domain/entities/auth_failure.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';

/// Account page: who is signed in, sign out, delete the account in the app
/// (constitution 8.5) after a confirmation.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'Your account, ratings, favourites and taste profile are deleted '
          'permanently.',
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(authControllerProvider.notifier).deleteAccount();
    } on AuthFailure catch (failure) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final user = ref.watch(authControllerProvider).valueOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('Profile', style: theme.textTheme.headlineLarge),
        ),
        const SizedBox(height: 16),
        if (user != null)
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(user.displayName, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(user.email, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        const SizedBox(height: 16),
        GlassButton(
          label: 'Sign out',
          icon: Icons.logout_rounded,
          variant: GlassButtonVariant.secondary,
          expand: true,
          onPressed: () => ref.read(authControllerProvider.notifier).logout(),
        ),
        const SizedBox(height: 12),
        GlassButton(
          label: 'Delete account',
          icon: Icons.delete_outline_rounded,
          variant: GlassButtonVariant.destructive,
          expand: true,
          onPressed: () => _confirmDelete(context, ref),
        ),
      ],
    );
  }
}
