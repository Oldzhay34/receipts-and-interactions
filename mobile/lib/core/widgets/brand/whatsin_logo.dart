import 'package:material_ui/material_ui.dart';

/// The app's name, shown on the sign-in pages and used as the window title.
const String kAppName = 'WhatsIn';

/// Brand colours of the logo tile. Fixed (not taken from the theme) so the
/// logo looks the same in light, dark and high-contrast mode.
const Color _tileStart = Color(0xFF0A66D8);
const Color _tileEnd = Color(0xFF2BB9A6);

/// WhatsIn logo: the mark (a bowl that three ingredients drop into) and the
/// word mark "WhatsIn". Read by screen readers as one image named "WhatsIn".
class WhatsInLogo extends StatelessWidget {
  const WhatsInLogo({super.key, this.markSize = 60});

  final double markSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.textTheme.headlineLarge ?? const TextStyle(fontSize: 32);
    return Semantics(
      label: kAppName,
      image: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            WhatsInMark(size: markSize),
            const SizedBox(width: 14),
            Text.rich(
              TextSpan(
                children: <TextSpan>[
                  TextSpan(
                    text: 'Whats',
                    style: TextStyle(color: theme.colorScheme.onSurface),
                  ),
                  TextSpan(
                    text: 'In',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              style: base.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The logo mark alone: a rounded blue-to-teal tile with a white bowl and
/// three ingredients falling into it. Decorative on its own.
class WhatsInMark extends StatelessWidget {
  const WhatsInMark({super.key, this.size = 60});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: _MarkPainter()),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Everything is drawn on a 100 x 100 sheet.
    canvas.scale(size.width / 100, size.height / 100);
    const tile = Rect.fromLTWH(0, 0, 100, 100);
    final rounded = RRect.fromRectAndRadius(tile, const Radius.circular(26));
    canvas.clipRRect(rounded);

    canvas.drawRRect(
      rounded,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[_tileStart, _tileEnd],
        ).createShader(tile),
    );

    // Soft light on the upper half of the tile.
    canvas.drawOval(
      const Rect.fromLTWH(-20, -46, 140, 96),
      Paint()..color = const Color(0x1FFFFFFF),
    );

    // Three ingredients dropping in, each with a short motion trail.
    const drops = <(Offset, double, Color)>[
      (Offset(32, 34), 9.0, Color(0xFFFF7A66)), // tomato
      (Offset(51, 22), 7.5, Color(0xFFFFD166)), // lemon
      (Offset(69, 35), 8.5, Color(0xFF8BE3A6)), // herb
    ];
    final trail = Paint()
      ..color = const Color(0x8CFFFFFF)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final outline = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    for (final (centre, radius, colour) in drops) {
      final top = centre.dy - radius;
      canvas.drawLine(
        Offset(centre.dx, top - 9),
        Offset(centre.dx, top - 3.5),
        trail,
      );
      canvas.drawCircle(centre, radius, Paint()..color = colour);
      canvas.drawCircle(centre, radius, outline);
    }

    final white = Paint()..color = Colors.white;
    // Bowl: rim, half-round body and foot.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(15, 50, 70, 8),
        const Radius.circular(4),
      ),
      white,
    );
    final body = Path()
      ..moveTo(19, 56)
      ..arcToPoint(
        const Offset(81, 56),
        radius: const Radius.circular(31),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(body, white);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(38, 84, 24, 6),
        const Radius.circular(3),
      ),
      white,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}
