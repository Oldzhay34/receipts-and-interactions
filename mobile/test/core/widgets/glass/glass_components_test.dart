import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';

import '../../../helpers/test_app.dart';

const double _min = GlassAccessibility.minTapTarget;

void _expectTapTarget(WidgetTester tester, Finder finder) {
  final size = tester.getSize(finder);
  expect(size.width, greaterThanOrEqualTo(_min), reason: '$finder width');
  expect(size.height, greaterThanOrEqualTo(_min), reason: '$finder height');
}

void main() {
  group('GlassButton', () {
    testWidgets('is at least 44x44 pt even with a one-letter label',
        (tester) async {
      await tester.pumpWidget(
        testApp(Center(child: GlassButton(label: 'A', onPressed: () {}))),
      );
      _expectTapTarget(tester, find.byType(GlassButton));
    });

    testWidgets('calls onPressed; disabled and loading do not',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        testApp(
          Column(
            children: <Widget>[
              GlassButton(label: 'Go', onPressed: () => taps++),
              const GlassButton(label: 'Off', onPressed: null),
              GlassButton(label: 'Busy', loading: true, onPressed: () => taps++),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.tap(find.text('Off'), warnIfMissed: false);
      await tester.tap(find.text('Busy'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(taps, 1);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    });

    testWidgets('exposes button semantics with its label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        testApp(Center(child: GlassButton(label: 'Sign in', onPressed: () {}))),
      );
      expect(
        tester.getSemantics(find.byType(GlassButton)),
        isSemantics(
          label: 'Sign in',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('no press animation when animations are disabled',
        (tester) async {
      await tester.pumpWidget(
        testApp(
          Center(child: GlassButton(label: 'Go', onPressed: () {})),
          disableAnimations: true,
        ),
      );
      expect(
        find.descendant(
          of: find.byType(GlassButton),
          matching: find.byType(AnimatedOpacity),
        ),
        findsNothing,
      );
    });
  });

  group('GlassChip', () {
    testWidgets('chip and its remove button are 44 pt targets',
        (tester) async {
      var removed = false;
      bool? selected;
      await tester.pumpWidget(
        testApp(
          Center(
            child: GlassChip(
              label: 'garlic',
              onSelected: (value) => selected = value,
              onDeleted: () => removed = true,
            ),
          ),
        ),
      );
      _expectTapTarget(tester, find.byType(GlassChip));
      final remove = find.byIcon(Icons.close_rounded);
      final removeBox = find.ancestor(of: remove, matching: find.byType(SizedBox)).first;
      _expectTapTarget(tester, removeBox);

      await tester.tap(find.text('garlic'));
      expect(selected, isTrue);
      await tester.tap(remove);
      expect(removed, isTrue);
    });
  });

  group('GlassNavBar', () {
    testWidgets('tabs are 44 pt targets and report the tapped index',
        (tester) async {
      int? tapped;
      await tester.pumpWidget(
        testApp(
          Align(
            alignment: Alignment.bottomCenter,
            child: GlassNavBar(
              items: const <GlassNavItem>[
                GlassNavItem(icon: Icons.home, label: 'Home'),
                GlassNavItem(icon: Icons.person, label: 'Profile'),
              ],
              currentIndex: 0,
              onSelected: (i) => tapped = i,
            ),
          ),
        ),
      );
      for (final label in <String>['Home', 'Profile']) {
        final tab = find.ancestor(
          of: find.text(label),
          matching: find.byType(ConstrainedBox),
        );
        _expectTapTarget(tester, tab.first);
      }
      await tester.tap(find.text('Profile'));
      expect(tapped, 1);
    });
  });

  group('GlassTextField', () {
    testWidgets('shows label and error, at least 44 pt high', (tester) async {
      await tester.pumpWidget(
        testApp(
          const Padding(
            padding: EdgeInsets.all(16),
            child: GlassTextField(label: 'Email', errorText: 'Enter your email.'),
          ),
        ),
      );
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Enter your email.'), findsOneWidget);
      expect(
        tester.getSize(find.byType(TextField)).height,
        greaterThanOrEqualTo(_min),
      );
    });

    testWidgets('typing reaches onChanged', (tester) async {
      String? value;
      await tester.pumpWidget(
        testApp(
          Padding(
            padding: const EdgeInsets.all(16),
            child: GlassTextField(label: 'Email', onChanged: (v) => value = v),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'ada@example.com');
      expect(value, 'ada@example.com');
    });
  });

  group('Dynamic Type', () {
    for (final scale in <double>[1.0, 2.0, 3.0]) {
      testWidgets('gallery lays out without overflow at text scale $scale',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(testApp(const GlassGallery(), textScale: scale));
        await tester.pump();
        expect(tester.takeException(), isNull);
        _expectTapTarget(tester, find.widgetWithText(GlassButton, 'Primary'));
      });
    }
  });
}
