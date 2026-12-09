import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/account_controller.dart';
import '../formatters.dart';
import '../widgets/confirm_delete_dialog.dart';

/// Profile tab: who is signed in, sign out, and in-app account deletion
/// (constitution 8.5) after a confirmation. The page only shows state; the
/// actions run in [AccountController].
class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});

  Future<void> _onDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmDeleteAccount(context);
    if (!confirmed || !context.mounted) return;
    await ref.read(accountControllerProvider.notifier).deleteAccount();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final account = ref.watch(accountControllerProvider);
    final controller = ref.read(accountControllerProvider.notifier);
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
                const SizedBox(height: 8),
                Text(
                  'Member since ${formatDate(user.createdAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        if (account.failure != null) _FailureBanner(account.failure!),
        GlassButton(
          label: 'Sign out',
          icon: Icons.logout_rounded,
          variant: GlassButtonVariant.secondary,
          expand: true,
          loading: account.busy == AccountAction.signOut,
          onPressed: account.isBusy ? null : controller.signOut,
        ),
        const SizedBox(height: 12),
        GlassButton(
          label: 'Delete account',
          icon: Icons.delete_outline_rounded,
          variant: GlassButtonVariant.destructive,
          expand: true,
          loading: account.busy == AccountAction.deleteAccount,
          onPressed: account.isBusy ? null : () => _onDelete(context, ref),
        ),
        const SizedBox(height: 8),
        Text(
          'Deleting your account removes your ratings, favourites and taste '
          'profile from the server.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Error of the last failed action, above the buttons.
class _FailureBanner extends StatelessWidget {
  const _FailureBanner(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}
