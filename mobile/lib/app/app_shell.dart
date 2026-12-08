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

  static const _tabs = <String>[AppRoutes.home, AppRoutes.profile];
  static const _items = <GlassNavItem>[
    GlassNavItem(
      icon: Icons.restaurant_menu_outlined,
      activeIcon: Icons.restaurant_menu,
      label: 'Recipes',
    ),
    GlassNavItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Profile',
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
