import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';
import 'package:product_catalogue_creator/services/readable_catalogue_csv_service.dart';

void main() {
  const service = ReadableCatalogueCsvService();

  test(
    'exports drafts and ready copies with UTF-8 BOM, warnings, and photo counts',
    () {
      final now = DateTime.utc(2026, 12, 4, 18, 30);
      final draft = BookCopy(
        id: 'copy-draft',
        sku: 'BOOK-DRAFT1',
        rawBarcode: '9780747532743',
        isbn10: '0747532745',
        isbn13: '9780747532743',
        title: "Harry Potter and the Philosopher's Stone",
        authors: const ['J. K. Rowling'],
        publisher: 'Bloomsbury',
        publicationDate: '1997',
        location: 'Shelf A1',
        condition: BookCondition.good,
        priceMinor: 1500,
        currency: 'EUR',
        riskLevel: CollectibleRiskLevel.high,
        riskReasons: const ['Check copyright page and number line.'],
        watchlistMatch: true,
        listingStatus: ListingStatus.draft,
        createdAt: now,
        updatedAt: now,
      );

      final ready = BookCopy(
        id: 'copy-ready',
        sku: 'BOOK-READY1',
        rawBarcode: '9780500203774',
        isbn13: '9780500203774',
        title: '=DangerousTitle',
        notes: '+Check spine',
        location: 'Box 2',
        quantity: 2,
        condition: BookCondition.veryGood,
        priceMinor: 2450,
        currency: 'EUR',
        listingStatus: ListingStatus.ready,
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      );

      final frontPhoto = BookPhoto(
        id: 'photo-1',
        bookId: ready.id,
        role: BookPhotoRole.front,
        fileName: 'front.jpg',
        mimeType: 'image/jpeg',
        bytes: Uint8List.fromList([0xff, 0xd8, 0xff]),
        createdAt: now,
      );

      final bytes = service.exportCsv(
        copies: [ready, draft],
        photosByBook: {
          ready.id: [frontPhoto],
        },
      );

      // UTF-8 BOM ensures Excel opens European characters and € cleanly.
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      final rows = Csv(autoDetect: false).decode(text);

      expect(rows, hasLength(3));
      expect(rows[0][0], 'Title');
      expect(rows[0][12], 'Collectible Warning');

      // Newest updated comes first: draft row.
      expect(rows[1][0], "Harry Potter and the Philosopher's Stone");
      expect(rows[1][5], '9780747532743');
      expect(rows[1][10], '15.00');
      expect(rows[1][12], 'HIGH-VALUE VARIANT POSSIBLE');
      expect(rows[1][14], 'Not yet');
      expect(rows[1][15], 'Draft');
      expect(rows[1][16], '0');

      // Formula-prefixed free text is safely neutralized for Excel.
      expect(rows[2][0], "'=DangerousTitle");
      expect(rows[2][10], '24.50');
      expect(rows[2][15], 'Ready to export');
      expect(rows[2][16], '1');
      expect(rows[2][17], "'+Check spine");
    },
  );
}
