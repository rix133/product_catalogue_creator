import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';

void main() {
  final now = DateTime.utc(2026, 8, 31);

  test('JSON round trip keeps identity, readiness, and inspection state', () {
    final source = BookCopy(
      id: 'copy-1',
      sku: 'BOOK-COPY1',
      rawBarcode: '9780306406157',
      isbn10: '0306406152',
      isbn13: '9780306406157',
      title: 'A tested book',
      authors: const ['A. Writer'],
      condition: BookCondition.good,
      priceMinor: 1299,
      riskLevel: CollectibleRiskLevel.high,
      riskReasons: const ['Check the printing line.'],
      watchlistMatch: true,
      physicalInspectionComplete: true,
      listingStatus: ListingStatus.ready,
      createdAt: now,
      updatedAt: now,
      revision: 4,
    );

    final restored = BookCopy.fromJson(source.toJson());

    expect(restored.id, source.id);
    expect(restored.sku, source.sku);
    expect(restored.authors, source.authors);
    expect(restored.riskLevel, CollectibleRiskLevel.high);
    expect(restored.physicalInspectionComplete, isTrue);
    expect(restored.listingStatus, ListingStatus.ready);
    expect(restored.revision, 4);
  });

  test('high-risk readiness requires a persisted physical inspection', () {
    final source = BookCopy(
      id: 'copy-1',
      sku: 'BOOK-COPY1',
      rawBarcode: '9780306406157',
      isbn13: '9780306406157',
      title: 'A tested book',
      condition: BookCondition.good,
      priceMinor: 1299,
      riskLevel: CollectibleRiskLevel.high,
      createdAt: now,
      updatedAt: now,
    );

    expect(source.readinessProblem, contains('inspection'));
    expect(
      source.copyWith(physicalInspectionComplete: true).readinessProblem,
      isNull,
    );
  });

  test('domain collections and physical photo bytes are defensive copies', () {
    final authors = <String>['A. Writer'];
    final reasons = <String>['A reason'];
    final sources = <String, String>{'title': 'Open Library'};
    final book = BookCopy(
      id: 'copy-1',
      sku: 'BOOK-COPY1',
      rawBarcode: '9780306406157',
      isbn13: '9780306406157',
      authors: authors,
      riskReasons: reasons,
      metadataSources: sources,
      createdAt: now,
      updatedAt: now,
    );
    authors.add('Changed outside');
    reasons.clear();
    sources.clear();

    expect(book.authors, const ['A. Writer']);
    expect(book.riskReasons, const ['A reason']);
    expect(book.metadataSources, const {'title': 'Open Library'});
    expect(() => book.authors.add('No'), throwsUnsupportedError);

    final input = Uint8List.fromList([1, 2, 3]);
    final photo = BookPhoto(
      id: 'photo-1',
      bookId: book.id,
      role: BookPhotoRole.front,
      fileName: 'front.jpg',
      mimeType: 'image/jpeg',
      bytes: input,
      createdAt: now,
    );
    input[0] = 9;
    final exposed = photo.bytes;
    exposed[1] = 9;

    expect(photo.bytes, [1, 2, 3]);
  });
}
