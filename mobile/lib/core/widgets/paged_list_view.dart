import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../paging/paged_controller.dart';
import 'state_views.dart';

/// A screen made of a title and a paged list: spinner, error with "Try
/// again", empty state, the items, and "load more" at the end. Pull down to
/// refresh. Shows state only; [onRefresh], [onRetry] and [onLoadMore] are the
/// controller's.
class PagedListView<T> extends StatelessWidget {
  const PagedListView({
    super.key,
    required this.title,
    required this.state,
    required this.itemBuilder,
    required this.empty,
    required this.loadingLabel,
    required this.onRefresh,
    required this.onRetry,
    required this.onLoadMore,
  });

  final String title;
  final PagedState<T> state;
  final Widget Function(BuildContext context, T item) itemBuilder;

  /// Shown when there is nothing yet (usually an [EmptyState]).
  final Widget empty;
  final String loadingLabel;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = state;
    final items = current is PagedLoaded<T> ? current.items : const <Never>[];
    final header = Semantics(
      header: true,
      child: Text(title, style: theme.textTheme.headlineLarge),
    );
    // 0 = header, 1 = state area (non-list states), then the items, then the
    // footer (load more / notice).
    final lead = current is PagedLoaded<T> ? 1 : 2;
    final footer = current is PagedLoaded<T> &&
        (current.hasMore || current.notice != null);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
        itemCount: lead + items.length + (footer ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: header,
            );
          }
          if (current is! PagedLoaded<T>) {
            return switch (current) {
              PagedLoading<T>() => LoadingState(label: loadingLabel),
              PagedError<T>(:final message) =>
                ErrorState(message: message, onRetry: onRetry),
              PagedEmpty<T>() => empty,
              PagedLoaded<T>() => const SizedBox.shrink(),
            };
          }
          final itemIndex = index - lead;
          if (itemIndex < current.items.length) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: itemBuilder(context, current.items[itemIndex]),
            );
          }
          return _Footer(state: current, onLoadMore: onLoadMore);
        },
      ),
    );
  }
}

class _Footer extends StatefulWidget {
  const _Footer({required this.state, required this.onLoadMore});

  final PagedLoaded<Object?> state;
  final VoidCallback onLoadMore;

  @override
  State<_Footer> createState() => _FooterState();
}

class _FooterState extends State<_Footer> {
  @override
  void initState() {
    super.initState();
    _maybeLoad();
  }

  @override
  void didUpdateWidget(_Footer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeLoad();
  }

  // The footer is built only when the user scrolled to the end of the list,
  // so showing it is the signal to fetch the next page.
  void _maybeLoad() {
    final state = widget.state;
    if (state.notice != null || state.loadingMore || !state.hasMore) return;
    unawaited(
      SchedulerBinding.instance.endOfFrame.then((_) {
        if (mounted) widget.onLoadMore();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final notice = state.notice;
    if (notice != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: ErrorState(message: notice, onRetry: widget.onLoadMore),
      );
    }
    return const LoadingState(label: 'Loading more');
  }
}
