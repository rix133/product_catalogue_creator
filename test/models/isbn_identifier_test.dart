import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/isbn_identifier.dart';

void main() {
  group('IsbnIdentifier', () {
    test('normalizes a formatted ISBN-13 and derives ISBN-10', () {
      final identifier = IsbnIdentifier.parse('ISBN-13: 978-0-7475-3274-3');

      expect(identifier.type, IsbnIdentifierType.isbn13);
      expect(identifier.normalizedValue, '9780747532743');
      expect(identifier.canonicalValue, '9780747532743');
      expect(identifier.isbn10, '0747532745');
      expect(identifier.isbn13, '9780747532743');
      expect(identifier.ean13, '9780747532743');
    });

    test('validates an ISBN-10 ending in X and converts it to ISBN-13', () {
      final identifier = IsbnIdentifier.parse('0-937986-50-X');

      expect(identifier.type, IsbnIdentifierType.isbn10);
      expect(identifier.isbn10, '093798650X');
      expect(identifier.isbn13, '9780937986509');
    });

    test('keeps a non-book EAN distinct from ISBN', () {
      final identifier = IsbnIdentifier.parse('4006381333931');

      expect(identifier.type, IsbnIdentifierType.ean13);
      expect(identifier.isIsbn, isFalse);
      expect(identifier.isbn10, isNull);
      expect(identifier.isbn13, isNull);
      expect(identifier.ean13, '4006381333931');
    });

    test('rejects cancellation, blank input, and invalid checksums', () {
      expect(IsbnIdentifier.tryParse(null), isNull);
      expect(IsbnIdentifier.tryParse(''), isNull);
      expect(IsbnIdentifier.tryParse('9780747532744'), isNull);
      expect(IsbnIdentifier.tryParse('0747532746'), isNull);
      expect(
        () => IsbnIdentifier.parse('not a barcode'),
        throwsA(isA<FormatException>()),
      );
    });

    test('compares equivalent ISBN-10 and ISBN-13 values equally', () {
      final isbn10 = IsbnIdentifier.parse('0747532745');
      final isbn13 = IsbnIdentifier.parse('9780747532743');

      expect(isbn10, isbn13);
      expect(isbn10.hashCode, isbn13.hashCode);
    });
  });
}
