import 'package:cupertino_ui/cupertino_ui.dart';

/// Asks before the irreversible account deletion. True only on "Delete".
Future<bool> confirmDeleteAccount(BuildContext context) async {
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
  return confirmed == true;
}
