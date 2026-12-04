import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/services/woocommerce_bundle_service.dart';

void main() {
  final now = DateTime.utc(2026, 8, 31, 15);

  group('WooCommerceBundleService', () {
    test(
      'exports one draft row per ready physical copy with front photo first',
      () {
        final ready = _copy(
          id: 'copy-ready',
          sku: 'BOOK-READY',
          now: now,
          status: ListingStatus.ready,
          referenceCoverUrl: 'https://covers.example/not-physical.jpg',
        );
        final draft = _copy(
          id: 'copy-draft',
          sku: 'BOOK-DRAFT',
          now: now,
          status: ListingStatus.draft,
        );
        final back = _photo(
          id: 'back-photo',
          copyId: ready.id,
          role: BookPhotoRole.back,
          now: now,
        );
        final front = _photo(
          id: 'front-photo',
          copyId: ready.id,
          role: BookPhotoRole.front,
          now: now.add(const Duration(seconds: 1)),
        );

        final result = const WooCommerceBundleService().exportBundle(
          copies: [draft, ready],
          photos: [back, front],
          createdAt: now,
        );

        expect(result.exportedCount, 1);
        expect(result.skipped, hasLength(1));
        expect(result.skipped.single.copyId, draft.id);
        expect(result.imageFileNames, hasLength(2));
        expect(result.imageFileNames.first, contains('front'));

        final archive = ZipDecoder().decodeBytes(result.bytes);
        expect(
          archive.map((entry) => entry.name),
          containsAll(<String>[
            'woocommerce_products.csv',
            'IMPORT_INSTRUCTIONS.txt',
            'export_report.json',
            ...result.imageFileNames.map((name) => 'images/$name'),
          ]),
        );
        final csvText = utf8.decode(
          archive.find('woocommerce_products.csv')!.readBytes()!,
        );
        final rows = Csv(autoDetect: false).decode(csvText);
        expect(rows, hasLength(2));
        final row = <String, String>{
          for (var index = 0; index < rows.first.length; index++)
            rows.first[index].toString().replaceFirst('\ufeff', ''):
                rows[1][index].toString(),
        };
        expect(row['Type'], 'simple');
        expect(row['SKU'], ready.sku);
        expect(row['Published'], '-1');
        expect(row['Regular price'], '12.34');
        expect(row['Stock'], '1');
        expect(row['Attribute 1 name'], 'ISBN');
        expect(row['Attribute 1 value(s)'], ready.isbn13);
        expect(row['Attribute 2 name'], 'Condition');
        expect(row['Attribute 2 value(s)'], BookCondition.good.label);
        expect(row['Meta: physical_copy_id'], ready.id);
        expect(row['Images']!.split(', ').first, result.imageFileNames.first);
        expect(csvText, isNot(contains(ready.referenceCoverUrl!)));

        final instructions = utf8.decode(
          archive.find('IMPORT_INSTRUCTIONS.txt')!.readBytes()!,
        );
        expect(instructions, contains('Media > Add New'));
        expect(instructions, contains('Published = -1'));
        expect(instructions, contains('No online/reference cover images'));
        final report = Map<String, Object?>.from(
          jsonDecode(
                utf8.decode(archive.find('export_report.json')!.readBytes()!),
              )
              as Map<Object?, Object?>,
        );
        expect(report['exported_count'], 1);
        expect(report['skipped_count'], 1);
        expect(report['store_currency'], 'EUR');
        expect(report['published_value'], -1);
      },
    );

    test('uses stable image basenames and never adds reference covers', () {
      final copy = _copy(
        id: 'copy-1',
        sku: 'BOOK 1',
        now: now,
        status: ListingStatus.ready,
        referenceCoverUrl: 'https://example.invalid/reference.jpg',
      );
      final photo = _photo(
        id: 'photo/odd name',
        copyId: copy.id,
        role: BookPhotoRole.front,
        now: now,
      );
      const service = WooCommerceBundleService();

      final first = service.exportBundle(
        copies: [copy],
        photos: [photo],
        createdAt: now,
      );
      final second = service.exportBundle(
        copies: [copy],
        photos: [photo],
        createdAt: now.add(const Duration(days: 1)),
      );

      expect(first.imageFileNames, second.imageFileNames);
      expect(first.imageFileNames.single, isNot(contains('/')));
      final archive = ZipDecoder().decodeBytes(first.bytes);
      expect(
        archive.where((entry) => entry.name.startsWith('images/')),
        hasLength(1),
      );
      final allTextFiles = archive
          .where((entry) => !entry.name.startsWith('images/'))
          .map((entry) => utf8.decode(entry.readBytes()!))
          .join('\n');
      expect(allTextFiles, isNot(contains(copy.referenceCoverUrl!)));
    });

    test('skips ready records that are unsafe for the store import', () {
      final wrongCurrency = _copy(
        id: 'copy-usd',
        sku: 'BOOK-USD',
        now: now,
        status: ListingStatus.ready,
        currency: 'USD',
      );

      final result = const WooCommerceBundleService().exportBundle(
        copies: [wrongCurrency],
        photos: const [],
        createdAt: now,
        storeCurrency: 'EUR',
      );

      expect(result.exportedCount, 0);
      expect(result.skipped.single.reason, contains('does not match'));
      final archive = ZipDecoder().decodeBytes(result.bytes);
      final rows = Csv(autoDetect: false).decode(
        utf8.decode(archive.find('woocommerce_products.csv')!.readBytes()!),
      );
      expect(rows, hasLength(1));
    });

    test('rejects duplicate SKUs among ready physical copies', () {
      final first = _copy(
        id: 'copy-1',
        sku: 'SAME-SKU',
        now: now,
        status: ListingStatus.ready,
      );
      final second = _copy(
        id: 'copy-2',
        sku: 'same-sku',
        now: now,
        status: ListingStatus.ready,
      );

      expect(
        () => const WooCommerceBundleService().exportBundle(
          copies: [first, second],
          photos: const [],
          createdAt: now,
        ),
        throwsA(
          isA<WooCommerceExportException>().having(
            (error) => error.message,
            'message',
            contains('duplicate SKU'),
          ),
        ),
      );
    });
  });
}

BookCopy _copy({
  required String id,
  required String sku,
  required DateTime now,
  required ListingStatus status,
  String currency = 'EUR',
  String? referenceCoverUrl,
}) => BookCopy(
  id: id,
  sku: sku,
  rawBarcode: '9780306406157',
  isbn13: '9780306406157',
  title: 'A physical book copy',
  authors: const ['A. Writer'],
  publisher: 'Example Press',
  publicationDate: '2025',
  notes: 'Small mark on the back.',
  condition: BookCondition.good,
  priceMinor: 1234,
  currency: currency,
  referenceCoverUrl: referenceCoverUrl,
  listingStatus: status,
  quantity: 1,
  createdAt: now,
  updatedAt: now,
);

BookPhoto _photo({
  required String id,
  required String copyId,
  required BookPhotoRole role,
  required DateTime now,
}) => BookPhoto(
  id: id,
  bookId: copyId,
  role: role,
  fileName: 'camera-image.jpg',
  mimeType: 'image/jpeg',
  bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
  createdAt: now,
);
