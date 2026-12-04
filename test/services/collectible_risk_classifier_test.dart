import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';
import 'package:product_catalogue_creator/models/isbn_identifier.dart';
import 'package:product_catalogue_creator/services/collectible_risk_assets.dart';
import 'package:product_catalogue_creator/services/collectible_risk_classifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CollectibleRiskClassifier', () {
    late CollectibleRiskClassifier classifier;

    setUpAll(() async {
      classifier = await CollectibleRiskAssetLoader().loadClassifier();
    });

    test(
      '9780747532743 stays HIGH-VALUE VARIANT POSSIBLE despite a low generic price',
      () {
        const ordinaryGenericPrice = 11.0;
        final assessment = classifier.classify(
          identifier: IsbnIdentifier.parse('9780747532743'),
        );

        expect(ordinaryGenericPrice, 11.0);
        expect(assessment.level, CollectibleRiskLevel.high);
        expect(assessment.level.displayLabel, 'HIGH-VALUE VARIANT POSSIBLE');
        expect(assessment.hasWatchlistMatch, isTrue);
        expect(assessment.requiresPhysicalInspection, isTrue);
        expect(
          assessment.reasons.join(' '),
          contains('Full number line ending in 1'),
        );
      },
    );

    test('an equivalent ISBN-10 hits the ISBN-13 watchlist entry', () {
      final assessment = classifier.classify(
        identifier: IsbnIdentifier.parse('0-7475-3274-5'),
      );

      expect(assessment.level, CollectibleRiskLevel.high);
      expect(assessment.watchlistMatches.single.isbn13, '9780747532743');
    });

    test('TASCHEN and SUMO metadata triggers the configured high rule', () {
      final assessment = classifier.classify(
        title: 'Helmut Newton SUMO',
        publisher: 'TASCHEN',
      );

      expect(assessment.level, CollectibleRiskLevel.high);
      expect(assessment.matchedRuleIds, contains('taschen_sumo'));
      expect(assessment.hasWatchlistMatch, isFalse);
    });

    test('weak first-published wording only requests a condition check', () {
      final assessment = classifier.classify(
        description: 'First published in Great Britain in 1998.',
      );

      expect(assessment.level, CollectibleRiskLevel.check);
      expect(assessment.matchedRuleIds, contains('first_published'));
    });

    test('ordinary metadata remains normal', () {
      final assessment = classifier.classify(
        identifier: IsbnIdentifier.parse('9780140328721'),
        title: 'Matilda',
        publisher: 'Puffin',
      );

      expect(assessment.level, CollectibleRiskLevel.normal);
      expect(assessment.requiresPhysicalInspection, isFalse);
      expect(assessment.reasons, isEmpty);
    });
  });
}
