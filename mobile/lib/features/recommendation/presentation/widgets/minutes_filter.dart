import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../core/widgets/glass/glass.dart';
import '../../domain/entities/minutes_bin.dart';
import '../controllers/query_controller.dart';

/// Preparation-time filter as a segmented control: Any / Quick / Medium /
/// Long. The segments wrap onto a second line at large text sizes instead of
/// overflowing (Dynamic Type).
class MinutesFilter extends ConsumerWidget {
  const MinutesFilter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      recommendationQueryProvider.select((query) => query.minutesBin),
    );
    void choose(MinutesBin? bin) =>
        ref.read(recommendationQueryProvider.notifier).setMinutesBin(bin);
    return Semantics(
      container: true,
      label: 'Preparation time',
      child: GlassSurface(
        showShadow: false,
        padding: const EdgeInsets.all(4),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: <Widget>[
            MinutesSegment(
              label: 'Any',
              selected: selected == null,
              onTap: () => choose(null),
            ),
            for (final bin in MinutesBin.values)
              MinutesSegment(
                label: bin.label,
                selected: selected == bin,
                onTap: () => choose(bin),
              ),
          ],
        ),
      ),
    );
  }
}

/// One segment: at least 44 pt, exclusive-selection semantics.
class MinutesSegment extends StatelessWidget {
  const MinutesSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = GlassStyle.of(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label == 'Any' ? 'Any preparation time' : '$label preparation time',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: GlassAccessibility.minTapTarget,
            minHeight: GlassAccessibility.minTapTarget,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? style.accent : null,
              borderRadius: BorderRadius.circular(style.radius * 0.6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? style.onAccent
                        : theme.colorScheme.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
