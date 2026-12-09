import 'package:material_ui/material_ui.dart';
import 'package:food_recsys/core/theme/app_theme.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';

/// Wraps [child] in the app theme with the given accessibility settings.
Widget testApp(
  Widget child, {
  Brightness brightness = Brightness.light,
  bool highContrast = false,
  bool disableAnimations = false,
  double textScale = 1.0,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        highContrast: highContrast,
        disableAnimations: disableAnimations,
        textScaler: TextScaler.linear(textScale),
      ),
      child: appChild!,
    ),
    home: Scaffold(body: GlassBackground(child: child)),
  );
}

/// Every component of the design system on one screen (widget and golden
/// tests).
class GlassGallery extends StatelessWidget {
  const GlassGallery({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('Glass card'),
                const SizedBox(height: 12),
                const GlassTextField(label: 'Email', icon: Icons.mail_outline),
                const SizedBox(height: 12),
                const GlassTextField(
                  label: 'Password',
                  obscureText: true,
                  errorText: 'Use at least 8 characters.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    GlassChip(label: 'garlic', selected: true, onSelected: (_) {}),
                    GlassChip(label: 'lemon', onSelected: (_) {}),
                    GlassChip(label: 'chicken', onDeleted: () {}),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GlassButton(label: 'Primary', expand: true, onPressed: () {}),
          const SizedBox(height: 8),
          GlassButton(
            label: 'Secondary',
            variant: GlassButtonVariant.secondary,
            expand: true,
            onPressed: () {},
          ),
          const SizedBox(height: 8),
          GlassButton(
            label: 'Delete',
            variant: GlassButtonVariant.destructive,
            icon: Icons.delete_outline,
            expand: true,
            onPressed: () {},
          ),
          const SizedBox(height: 8),
          const GlassButton(label: 'Disabled', expand: true, onPressed: null),
          const SizedBox(height: 16),
          GlassNavBar(
            items: const <GlassNavItem>[
              GlassNavItem(icon: Icons.restaurant_menu, label: 'Recipes'),
              GlassNavItem(icon: Icons.person_outline, label: 'Profile'),
            ],
            currentIndex: 0,
            onSelected: (_) {},
          ),
        ],
      ),
    );
  }
}
