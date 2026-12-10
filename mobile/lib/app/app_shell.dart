import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/widgets/glass/glass.dart';

/// Signed-in layout: gradient background, the current tab page and the
/// floating glass tab bar.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  static const _tabs = <String>[
    AppRoutes.home,
    AppRoutes.favorites,
    AppRoutes.history,
    AppRoutes.profile,
  ];
  static const _items = <GlassNavItem>[
    GlassNavItem(
      icon: Icons.explore_outlined,
      activeIcon: Icons.explore,
      label: 'Discover',
    ),
    GlassNavItem(
      icon: Icons.favorite_border_rounded,
      activeIcon: Icons.favorite_rounded,
      label: 'Favorites',
    ),
    GlassNavItem(
      icon: Icons.history_rounded,
      label: 'History',
    ),
    GlassNavItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Account',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexOf(location);
    return Scaffold(
      extendBody: true,
      body: GlassBackground(child: SafeArea(bottom: false, child: child)),
      bottomNavigationBar: GlassNavBar(
        items: _items,
        currentIndex: index < 0 ? 0 : index,
        onSelected: (i) => context.go(_tabs[i]),
      ),
    );
  }
}
