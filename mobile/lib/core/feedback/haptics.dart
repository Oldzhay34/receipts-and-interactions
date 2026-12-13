import 'dart:async';

import 'package:flutter/services.dart';

/// Haptic feedback in one place, so screens say what happened, not how it
/// feels: [selection] for a choice, [light] for a tap, [success] for a
/// finished change and [error] for a refused one.
abstract final class Haptics {
  static void selection() => unawaited(HapticFeedback.selectionClick());

  static void light() => unawaited(HapticFeedback.lightImpact());

  static void success() => unawaited(HapticFeedback.mediumImpact());

  static void error() => unawaited(HapticFeedback.heavyImpact());
}
