import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/paging/paged_controller.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/entities/history_entry.dart';
import '../../domain/entities/history_failure.dart';
import '../../history_providers.dart';

/// The rating history, a page at a time. Reloads every time the tab opens
/// and when another user signs in.
final historyProvider = NotifierProvider.autoDispose<HistoryController,
    PagedState<HistoryEntry>>(HistoryController.new);

class HistoryController extends PagedController<HistoryEntry> {
  @override
  PagedState<HistoryEntry> build() {
    // Another user's history is never shown to the next user.
    ref.watch(authControllerProvider.select((auth) => auth.valueOrNull?.id));
    return super.build();
  }

  @override
  Future<({List<HistoryEntry> items, int total})> fetchPage(
    int offset,
    int limit,
  ) async {
    final page = await ref.read(getHistoryPageUseCaseProvider)(
      offset: offset,
      limit: limit,
    );
    return (items: page.entries, total: page.total);
  }

  @override
  Object keyOf(HistoryEntry item) => item.recipeId;

  @override
  String messageFor(Object error) => error is HistoryFailure
      ? error.message
      : 'Something went wrong. Please try again.';
}
