import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';
import 'package:product_catalogue_creator/widgets/risk_banner.dart';

void main() {
  testWidgets('high-risk banner is readable, semantic, and actionable', (
    tester,
  ) async {
    var inspected = false;
    final assessment = CollectibleRiskAssessment(
      level: CollectibleRiskLevel.high,
      reasons: const [
        'Inspect the copyright page and full printing number line.',
      ],
      watchlistMatches: const [],
      matchedRuleIds: const [],
    );
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: RiskBanner(
                  assessment: assessment,
                  onInspectPhysicalCopy: () => inspected = true,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('HIGH-VALUE VARIANT POSSIBLE'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('HIGH-VALUE VARIANT POSSIBLE.*generic ISBN price'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final heading = tester.widget<Text>(
      find.text('HIGH-VALUE VARIANT POSSIBLE'),
    );
    expect(heading.style?.fontSize, greaterThanOrEqualTo(22));

    final buttonFinder = find.widgetWithText(
      FilledButton,
      'Inspect physical copy',
    );
    expect(tester.getSize(buttonFinder).height, greaterThanOrEqualTo(48));
    await tester.ensureVisible(buttonFinder);
    await tester.pumpAndSettle();
    await tester.tap(buttonFinder);
    expect(inspected, isTrue);
    semantics.dispose();
  });
}
