import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/brand/whatsin_logo.dart';
import 'router_provider.dart';

/// Root widget: light/dark theme following the system, Dynamic Type through
/// the platform text scaler (not clamped), go_router navigation.
class FoodRecsysApp extends ConsumerWidget {
  const FoodRecsysApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
