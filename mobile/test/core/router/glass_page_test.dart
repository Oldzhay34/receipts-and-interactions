import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/router/glass_page.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool reduceMotion,
  bool slide = false,
}) {
  return tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Builder(
          builder: (context) {
            final page = glassPage<void>(
              key: const ValueKey<String>('page'),
              slide: slide,
              child: const SizedBox(key: ValueKey<String>('content')),
            );
            return page.transitionsBuilder(
              context,
              const AlwaysStoppedAnimation<double>(0.5),
              const AlwaysStoppedAnimation<double>(0),
              page.child,
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('fades the page in', (tester) async {
    await _pump(tester, reduceMotion: false);

    expect(find.byType(FadeTransition), findsOneWidget);
    expect(find.byType(SlideTransition), findsNothing);
    expect(find.byKey(const ValueKey<String>('content')), findsOneWidget);
  });

  testWidgets('can slide in as well', (tester) async {
    await _pump(tester, reduceMotion: false, slide: true);

    expect(find.byType(FadeTransition), findsOneWidget);
    expect(find.byType(SlideTransition), findsOneWidget);
  });

  testWidgets('shows the page without any motion when animations are off', (
    tester,
  ) async {
    await _pump(tester, reduceMotion: true, slide: true);

    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(SlideTransition), findsNothing);
    expect(find.byKey(const ValueKey<String>('content')), findsOneWidget);
  });
}
