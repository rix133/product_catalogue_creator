import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';
import 'package:product_catalogue_creator/services/collectible_risk_csv.dart';

void main() {
  group('CollectibleWatchlistCsvParser', () {
    test('preserves leading zeroes and quoted commas', () {
      const source = '''
priority,title,author,publisher_year,isbn10,isbn13_ean,valuable_state,screening_value,manual_check,source,present_in_old_scans
RED,Harry Potter,J. K. Rowling,"Bloomsbury, 1997",0747532745,9780747532743,First impression,Several thousand euro,"Check number line, issue points.",https://example.test,NO
''';

      final entries = const CollectibleWatchlistCsvParser().parse(source);

      expect(entries, hasLength(1));
      expect(entries.single.isbn10, '0747532745');
      expect(entries.single.publisherYear, 'Bloomsbury, 1997');
      expect(entries.single.manualCheck, 'Check number line, issue points.');
      expect(entries.single.riskLevel, CollectibleRiskLevel.high);
    });

    test('rejects a mismatched ISBN pair', () {
      const source = '''
priority,title,author,publisher_year,isbn10,isbn13_ean,valuable_state,screening_value,manual_check,source,present_in_old_scans
RED,Book,Author,1997,0747532745,9780747532699,First,Unknown,Check,https://example.test,NO
''';

      expect(
        () => const CollectibleWatchlistCsvParser().parse(source),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('CollectibleHeuristicsCsvParser', () {
    test('parses fields, term groups, and risk levels', () {
      const source = '''
id,enabled,risk_level,fields,all_terms,any_terms,reason
taschen_sumo,true,HIGH,title|publisher|description,taschen|sumo,,Inspect the physical copy.
''';

      final rules = const CollectibleHeuristicsCsvParser().parse(source);

      expect(rules, hasLength(1));
      expect(rules.single.enabled, isTrue);
      expect(rules.single.riskLevel, CollectibleRiskLevel.high);
      expect(
        rules.single.fields,
        containsAll([
          CollectibleMetadataField.title,
          CollectibleMetadataField.publisher,
          CollectibleMetadataField.description,
        ]),
      );
      expect(rules.single.allTerms, ['taschen', 'sumo']);
      expect(rules.single.anyTerms, isEmpty);
    });
  });
}
