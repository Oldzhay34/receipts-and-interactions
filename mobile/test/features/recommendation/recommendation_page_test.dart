// Widget tests of the recommendation screen: input, filter, result list,
// every state, pull-to-refresh, accessibility.

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/core/widgets/glass/glass.dart';
import 'package:food_recsys/features/recommendation/domain/entities/minutes_bin.dart';
import 'package:food_recsys/features/recommendation/domain/entities/recommendation.dart';
import 'package:food_recsys/features/recommendation/presentation/widgets/recommendation_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_recommendation_repository.dart';
import '../../helpers/pump_reco_app.dart';

Future<void> _addIngredient(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await settle(tester);
}

Future<void> _find(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(GlassButton, 'Find recipes'));
  await settle(tester);
}

void main() {
  testWidgets('idle: a hint and the find button is disabled', (tester) async {
    await pumpRecoApp(tester, recommendations: FakeRecommendationRepository());

    expect(
      find.text('Add what you have in the kitchen, then tap Find recipes.'),
      findsOneWidget,
    );
    final button =
        tester.widget<GlassButton>(find.widgetWithText(GlassButton, 'Find recipes'));
    expect(button.onPressed, isNull);
  });

  testWidgets('autocomplete: debounced suggestion becomes a chip',
      (tester) async {
    final repo = FakeRecommendationRepository()
      ..suggestions = <String>['garlic', 'garlic powder'];
    await pumpRecoApp(tester, recommendations: repo);

    await tester.enterText(find.byType(TextField), 'g');
    await tester.enterText(find.byType(TextField), 'ga');
    await settle(tester);
    expect(repo.suggestQueries, <String>['ga']);

    await tester.tap(find.text('garlic powder'));
    await settle(tester);

    expect(find.widgetWithText(GlassChip, 'garlic powder'), findsOneWidget);
    expect(find.text('garlic'), findsNothing);
  });

  testWidgets('a chosen ingredient can be removed again', (tester) async {
    await pumpRecoApp(tester, recommendations: FakeRecommendationRepository());
    await _addIngredient(tester, 'garlic');
    expect(find.widgetWithText(GlassChip, 'garlic'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(GlassChip, 'garlic'),
        matching: find.byIcon(Icons.close_rounded),
      ),
    );
    await settle(tester);
    expect(find.widgetWithText(GlassChip, 'garlic'), findsNothing);
  });

  testWidgets('a duplicate is refused with a notice', (tester) async {
    await pumpRecoApp(tester, recommendations: FakeRecommendationRepository());
    await _addIngredient(tester, 'garlic');
    await _addIngredient(tester, 'Garlic');

    expect(find.widgetWithText(GlassChip, 'garlic'), findsOneWidget);
    expect(find.text('Garlic is already in your list.'), findsOneWidget);
  });

  testWidgets('result list: cards, badges, rating, minutes', (tester) async {
    final repo = FakeRecommendationRepository();
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    expect(find.text('Garlic lemon chicken'), findsOneWidget);
    expect(find.text('Quick lemon pasta'), findsOneWidget);
    expect(find.text('82% match'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('20 min'), findsOneWidget);
    // Only the estimated rating gets the badge.
    expect(find.text('estimated'), findsOneWidget);
    // Decision (c): recipes the user rated stay in, with a badge.
    expect(find.text('You rated 4'), findsOneWidget);
    expect(find.text('Missing 1'), findsOneWidget);
    expect(repo.recommendIngredients.single, <String>['chicken']);
  });

  testWidgets('unrecognised ingredients get a warning above the list',
      (tester) async {
    final repo = FakeRecommendationRepository()
      ..result = const RecommendationResult(
        recommendations: sampleRecommendations,
        unknownIngredients: <String>['zzz', 'qqq'],
        mode: RecommendationMode.notPersonalized,
      );
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    expect(find.text('Not recognised and ignored: zzz, qqq.'), findsOneWidget);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
  });

  testWidgets('cold start explains how to get personal results',
      (tester) async {
    final repo = FakeRecommendationRepository()
      ..result = const RecommendationResult(
        recommendations: sampleRecommendations,
        unknownIngredients: <String>[],
        mode: RecommendationMode.coldStart,
      );
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    expect(
      find.text('Rate recipes you like and the list will be tailored to you.'),
      findsOneWidget,
    );
  });

  testWidgets('loading state while the request is running', (tester) async {
    final handle = tester.ensureSemantics();
    final gate = Completer<RecommendationResult>();
    final repo = FakeRecommendationRepository()
      ..onRecommend = (_, __) => gate.future;
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await tester.tap(find.widgetWithText(GlassButton, 'Find recipes'));
    await tester.pump();

    expect(find.bySemanticsLabel('Loading recipes'), findsOneWidget);

    gate.complete(sampleResult);
    await settle(tester);
    expect(find.bySemanticsLabel('Loading recipes'), findsNothing);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('empty state', (tester) async {
    final repo = FakeRecommendationRepository()
      ..result = const RecommendationResult(
        recommendations: <Recommendation>[],
        unknownIngredients: <String>[],
        mode: RecommendationMode.notPersonalized,
      );
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    expect(find.textContaining('No recipes'), findsOneWidget);
  });

  testWidgets('error state with a working "Try again"', (tester) async {
    final repo = FakeRecommendationRepository()..recommendError = networkFailure;
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    expect(find.text('Could not reach the server.'), findsOneWidget);

    repo.recommendError = null;
    await tester.tap(find.widgetWithText(GlassButton, 'Try again'));
    await settle(tester);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
    expect(find.text('Could not reach the server.'), findsNothing);
  });

  testWidgets('pull to refresh asks the server again', (tester) async {
    final repo = FakeRecommendationRepository();
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);
    expect(repo.recommendCalls, 1);

    await tester.fling(find.byType(RecommendationCard).first, const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(repo.recommendCalls, 2);
    expect(find.text('Garlic lemon chicken'), findsOneWidget);
  });

  testWidgets('the time filter sends minutes_bin and re-runs the search',
      (tester) async {
    final handle = tester.ensureSemantics();
    final repo = FakeRecommendationRepository();
    await pumpRecoApp(tester, recommendations: repo);
    await _addIngredient(tester, 'chicken');
    await _find(tester);
    expect(repo.recommendBins.single, isNull);

    await tester.tap(find.bySemanticsLabel('Quick preparation time'));
    await settle(tester);

    expect(repo.recommendCalls, 2);
    expect(repo.recommendBins.last, MinutesBin.quick);
    handle.dispose();
  });

  testWidgets('tapping a card opens the recipe with the user\'s ingredients '
      'highlighted', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRecoApp(tester, recommendations: FakeRecommendationRepository());
    await _addIngredient(tester, 'chicken');
    await _find(tester);

    await tester.tap(find.text('Garlic lemon chicken'));
    await settle(tester);

    expect(find.text('Ingredients (4)'), findsOneWidget);
    expect(find.bySemanticsLabel('chicken, you have this'), findsOneWidget);
    expect(find.bySemanticsLabel('thyme'), findsOneWidget);
    handle.dispose();
  });

  group('accessibility', () {
    testWidgets('interactive elements have labels and 44 pt targets',
        (tester) async {
      final handle = tester.ensureSemantics();
      final repo = FakeRecommendationRepository();
      await pumpRecoApp(tester, recommendations: repo);
      await _addIngredient(tester, 'chicken');
      await _find(tester);

      expect(find.bySemanticsLabel('Quick preparation time'), findsOneWidget);
      expect(find.bySemanticsLabel('Any preparation time'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RecommendationCard.semanticLabelOf(sampleRecommendations.first),
        ),
        findsOneWidget,
      );
      final quick =
          tester.getSemantics(find.bySemanticsLabel('Quick preparation time'));
      expect(quick.label, 'Quick preparation time');
      expect(quick.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      for (final label in <String>[
        'Any preparation time',
        'Quick preparation time',
        'Medium preparation time',
        'Long preparation time',
      ]) {
        final size = tester.getSize(find.bySemanticsLabel(label));
        expect(size.height, greaterThanOrEqualTo(GlassAccessibility.minTapTarget));
        expect(size.width, greaterThanOrEqualTo(GlassAccessibility.minTapTarget));
      }
      handle.dispose();
    });

    testWidgets('the card label says what is estimated', (tester) async {
      final label =
          RecommendationCard.semanticLabelOf(sampleRecommendations.last);
      expect(label, contains('estimated'));
      expect(label, contains('Quick lemon pasta'));
      expect(label, contains('20 min'));
    });

    testWidgets('no overflow at 3x text size (Dynamic Type)', (tester) async {
      // Phone width, very tall: the lazy list builds every part of the page.
      tester.view.physicalSize = const Size(390, 8000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = FakeRecommendationRepository()
        ..result = const RecommendationResult(
          recommendations: sampleRecommendations,
          unknownIngredients: <String>['a very long unknown ingredient name'],
          mode: RecommendationMode.personalized,
        );
      await pumpRecoApp(tester, recommendations: repo, textScale: 3);
      await _addIngredient(tester, 'extra virgin olive oil from italy');
      await _find(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Garlic lemon chicken'), findsOneWidget);
    });
  });
}
