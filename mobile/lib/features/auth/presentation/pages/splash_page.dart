import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/brand/whatsin_logo.dart';
import '../../../../core/widgets/glass/glass.dart';

/// Shown while the stored session is restored.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Semantics has no const constructor since Flutter 3.47.
    return Scaffold(
      body: GlassBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const WhatsInLogo(),
              const SizedBox(height: 32),
              Semantics(
                label: 'Loading',
                child: const CupertinoActivityIndicator(radius: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
