import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Which picture an [EmptyIllustration] draws above its bowl.
enum EmptyIllustrationKind {
  /// A heart: nothing saved yet.
  favorites,

  /// A star: nothing rated yet.
  history,

  /// A magnifier: nothing found.
  search,
}

/// Simple original vector picture for empty screens: a bowl with steam and
/// one symbol above it. Drawn with the theme colours, so it follows light and
/// dark mode. Decorative: hidden from screen readers (the text next to it
/// says what is empty).
class EmptyIllustration extends StatelessWidget {
  const EmptyIllustration({super.key, required this.kind, this.size = 132});

  final EmptyIllustrationKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _IllustrationPainter(
            kind: kind,
            accent: scheme.primary,
            line: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _IllustrationPainter extends CustomPainter {
  const _IllustrationPainter({
    required this.kind,
    required this.accent,
    required this.line,
  });

  final EmptyIllustrationKind kind;
  final Color accent;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    // Everything is drawn on a 100 x 100 sheet.
    canvas.scale(size.width / 100, size.height / 100);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = line;

    // Bowl.
    final bowl = Path()
      ..moveTo(18, 56)
      ..lineTo(82, 56)
      ..arcToPoint(const Offset(18, 56), radius: const Radius.circular(32))
      ..close();
    canvas
      ..drawPath(bowl, Paint()..color = accent.withValues(alpha: 0.14))
      ..drawPath(bowl, stroke)
      ..drawLine(const Offset(38, 90), const Offset(62, 90), stroke);

    // Steam.
    for (final x in <double>[38, 50, 62]) {
      final steam = Path()
        ..moveTo(x, 50)
        ..quadraticBezierTo(x - 5, 44, x, 38)
        ..quadraticBezierTo(x + 5, 32, x, 26);
      canvas.drawPath(steam, stroke..strokeWidth = 2);
    }
    stroke.strokeWidth = 3;

    final symbol = Paint()..color = accent;
    switch (kind) {
      case EmptyIllustrationKind.favorites:
        canvas.drawPath(_heart(50, 14, 8), symbol);
      case EmptyIllustrationKind.history:
        canvas.drawPath(_star(50, 14, 10), symbol);
      case EmptyIllustrationKind.search:
        canvas
          ..drawCircle(
            const Offset(48, 14),
            7,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round
              ..color = accent,
          )
          ..drawLine(
            const Offset(53, 19),
            const Offset(59, 25),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round
              ..color = accent,
          );
    }
  }

  static Path _heart(double cx, double cy, double s) {
    return Path()
      ..moveTo(cx, cy + s * 0.9)
      ..cubicTo(cx - s * 1.6, cy - s * 0.1, cx - s * 0.8, cy - s * 1.1, cx, cy - s * 0.35)
      ..cubicTo(cx + s * 0.8, cy - s * 1.1, cx + s * 1.6, cy - s * 0.1, cx, cy + s * 0.9)
      ..close();
  }

  static Path _star(double cx, double cy, double radius) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final point = Offset(cx + r * math.cos(angle), cy + r * math.sin(angle));
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_IllustrationPainter old) =>
      old.kind != kind || old.accent != accent || old.line != line;
}
