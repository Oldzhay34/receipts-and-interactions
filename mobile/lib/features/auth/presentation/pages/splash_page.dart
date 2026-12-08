import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../core/widgets/glass/glass.dart';

/// Shown while the stored session is restored.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: GlassBackground(
        child: Center(
          child: Semantics(
            label: 'Loading',
            child: CupertinoActivityIndicator(radius: 14),
          ),
        ),
      ),
    );
  }
}
