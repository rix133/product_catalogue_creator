import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';

import '../models/book_copy.dart';
import '../models/book_photo.dart';

class WooCommerceExportException implements Exception {
  const WooCommerceExportException(this.message);

  final String message;

  @override
  String toString() => 'WooCommerceExportException: $message';
}

class WooCommerceExportIssue {
  const WooCommerceExportIssue({required this.copyId, required this.reason});

  final String copyId;
  final String reason;

  Map<String, Object?> toJson() => {'copy_id': copyId, 'reason': reason};
}

class WooCommerceBundle {
  WooCommerceBundle({
    required Uint8List bytes,
    required this.exportedCount,
    required List<WooCommerceExportIssue> skipped,
    required List<String> imageFileNames,
  }) : bytes = Uint8List.fromList(bytes),
       skipped = List.unmodifiable(skipped),
       imageFileNames = List.unmodifiable(imageFileNames);

  final Uint8List bytes;
  final int exportedCount;
  final List<WooCommerceExportIssue> skipped;
  final List<String> imageFileNames;
}

/// Builds the computer handoff package for WooCommerce's core CSV importer.
///
/// It intentionally does not contact WordPress. The ZIP contains only draft
/// rows and photographs supplied as [BookPhoto] objects for physical copies;
/// [BookCopy.referenceCoverUrl] is never downloaded or added to Images.
class WooCommerceBundleService {
  const WooCommerceBundleService();

  static const csvPath = 'woocommerce_products.csv';
  static const instructionsPath = 'IMPORT_INSTRUCTIONS.txt';
  static const reportPath = 'export_report.json';

  WooCommerceBundle exportBundle({
    required List<BookCopy> copies,
    required List<BookPhoto> photos,
    required DateTime createdAt,
    String storeCurrency = 'EUR',
  }) {
    final normalizedCurrency = storeCurrency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(normalizedCurrency)) {
      throw const WooCommerceExportException(
        'Store currency must be a three-letter code such as EUR.',
      );
    }

    final photosByCopyId = <String, List<BookPhoto>>{};
    for (final photo in photos) {
      photosByCopyId.putIfAbsent(photo.bookId, () => []).add(photo);
    }
    for (final copyPhotos in photosByCopyId.values) {
      copyPhotos.sort(_comparePhotos);
    }

    final sortedCopies = [...copies]..sort((a, b) => a.id.compareTo(b.id));
    final seenCopyIds = <String>{};
    final seenSkus = <String>{};
    final seenPhotoIds = <String>{};
    final usedImageNames = <String>{};
    final imagePayloads = <String, Uint8List>{};
    final imageNames = <String>[];
    final issues = <WooCommerceExportIssue>[];
    final exported = <Map<String, Object?>>[];
    final rows = <List<dynamic>>[_headers];

    for (final copy in sortedCopies) {
      if (!seenCopyIds.add(copy.id)) {
        throw WooCommerceExportException(
          'Duplicate physical copy ID: ${copy.id}.',
        );
      }
      if (copy.listingStatus != ListingStatus.ready) {
        issues.add(
          WooCommerceExportIssue(copyId: copy.id, reason: 'Not marked ready.'),
        );
        continue;
      }

      final skuKey = copy.sku.trim().toLowerCase();
      if (skuKey.isNotEmpty && !seenSkus.add(skuKey)) {
        throw WooCommerceExportException(
          'Ready copies have a duplicate SKU: ${copy.sku}.',
        );
      }

      final storePhotos = (photosByCopyId[copy.id] ?? const <BookPhoto>[])
          .where((photo) => _isStorePhoto(photo.role))
          .toList(growable: false);
      final validationProblem = _validationProblem(
        copy,
        normalizedCurrency,
        storePhotos,
      );
      if (validationProblem != null) {
        issues.add(
          WooCommerceExportIssue(copyId: copy.id, reason: validationProblem),
        );
        continue;
      }
      final copyImageNames = <String>[];
      for (final photo in storePhotos) {
        if (!seenPhotoIds.add(photo.id)) {
          throw WooCommerceExportException(
            'Duplicate physical photo ID: ${photo.id}.',
          );
        }
        final extension = _extensionForMime(photo.mimeType);
        _validateImageBytes(photo.bytes, photo.mimeType, photo.id);
        final baseName =
            '${_stableComponent(copy.sku)}-'
            '${photo.role.name}-${_stableComponent(photo.id)}.$extension';
        if (!usedImageNames.add(baseName.toLowerCase())) {
          throw WooCommerceExportException(
            'Two physical photos resolve to the same filename: $baseName.',
          );
        }
        final path = 'images/$baseName';
        imagePayloads[path] = Uint8List.fromList(photo.bytes);
        imageNames.add(baseName);
        copyImageNames.add(baseName);
      }

      rows.add(_rowFor(copy, copyImageNames));
      exported.add({
        'copy_id': copy.id,
        'sku': copy.sku,
        'image_count': copyImageNames.length,
        'images': copyImageNames,
      });
    }

    final csv = Csv(addBom: true, autoDetect: false).encode(rows);
    final timestamp = createdAt.toUtc();
    final report = <String, Object?>{
      'format': 'woocommerce-handoff',
      'schema_version': 1,
      'created_at': timestamp.toIso8601String(),
      'store_currency': normalizedCurrency,
      'published_value': -1,
      'exported_count': exported.length,
      'skipped_count': issues.length,
      'exported': exported,
      'skipped': issues.map((issue) => issue.toJson()).toList(),
      'files': {
        'csv': csvPath,
        'image_directory': 'images',
        'instructions': instructionsPath,
      },
    };
    final instructions = _instructions(
      exportedCount: exported.length,
      imageCount: imageNames.length,
      skippedCount: issues.length,
      storeCurrency: normalizedCurrency,
    );

    final archive = Archive()
      ..addFile(ArchiveFile.bytes(csvPath, utf8.encode(csv)))
      ..addFile(ArchiveFile.bytes(instructionsPath, utf8.encode(instructions)))
      ..addFile(ArchiveFile.bytes(reportPath, utf8.encode(jsonEncode(report))));
    final imagePaths = imagePayloads.keys.toList()..sort();
    for (final path in imagePaths) {
      archive.addFile(ArchiveFile.bytes(path, imagePayloads[path]!));
    }
    final bytes = ZipEncoder().encodeBytes(archive, modified: timestamp);

    return WooCommerceBundle(
      bytes: bytes,
      exportedCount: exported.length,
      skipped: issues,
      imageFileNames: imageNames,
    );
  }

  static String? _validationProblem(
    BookCopy copy,
    String storeCurrency,
    List<BookPhoto> photos,
  ) {
    if (copy.id.trim().isEmpty) return 'Physical copy ID is missing.';
    if (copy.sku.trim().isEmpty) return 'SKU is missing.';
    if (copy.title.trim().isEmpty) return 'Title is missing.';
    if (copy.priceMinor == null || copy.priceMinor! < 0) {
      return 'Seller price is missing or invalid.';
    }
    if (copy.quantity < 1) return 'Stock quantity must be at least one.';
    if (copy.condition == BookCondition.notSet) {
      return 'Condition has not been assessed.';
    }
    if (copy.currency.trim().toUpperCase() != storeCurrency) {
      return 'Price currency ${copy.currency} does not match store currency '
          '$storeCurrency.';
    }
    if (copy.requiresPhysicalInspection && !copy.physicalInspectionComplete) {
      return 'The required physical edition inspection is incomplete.';
    }
    if (!photos.any((photo) => photo.role == BookPhotoRole.front)) {
      return 'A front-cover photo of the physical copy is required.';
    }
    return null;
  }

  static List<dynamic> _rowFor(BookCopy copy, List<String> imageNames) => [
    'simple',
    copy.sku,
    copy.title.trim(),
    -1,
    'visible',
    _description(copy),
    copy.quantity > 0 ? 1 : 0,
    copy.quantity,
    0,
    copy.quantity == 1 ? 1 : 0,
    _money(copy.priceMinor!),
    imageNames.join(', '),
    'ISBN',
    copy.isbn13,
    1,
    0,
    'Condition',
    copy.condition.label,
    1,
    0,
    copy.id,
  ];

  static String _description(BookCopy copy) {
    final lines = <String>[];
    if (copy.authorText.trim().isNotEmpty) {
      lines.add('Author: ${copy.authorText.trim()}');
    }
    if (copy.publisher.trim().isNotEmpty) {
      lines.add('Publisher: ${copy.publisher.trim()}');
    }
    if (copy.publicationDate.trim().isNotEmpty) {
      lines.add('Publication date: ${copy.publicationDate.trim()}');
    }
    lines
      ..add('Condition: ${copy.condition.label}')
      ..add('ISBN: ${copy.isbn13}');
    if (copy.notes.trim().isNotEmpty) {
      lines
        ..add('')
        ..add(copy.notes.trim());
    }
    return lines.join('\n');
  }

  static String _money(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';

  static String _stableComponent(String value) {
    var readable = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-');
    readable = readable.replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
    if (readable.isEmpty) readable = 'item';
    if (readable.length > 40) readable = readable.substring(0, 40);
    final digest = sha256
        .convert(utf8.encode(value))
        .toString()
        .substring(0, 8);
    return '$readable-$digest';
  }

  static int _comparePhotos(BookPhoto a, BookPhoto b) {
    final role = _photoOrder(a.role).compareTo(_photoOrder(b.role));
    if (role != 0) return role;
    final created = a.createdAt.compareTo(b.createdAt);
    if (created != 0) return created;
    return a.id.compareTo(b.id);
  }

  static int _photoOrder(BookPhotoRole role) => switch (role) {
    BookPhotoRole.front => 0,
    BookPhotoRole.back => 1,
    BookPhotoRole.spine => 2,
    BookPhotoRole.dustJacket => 3,
    BookPhotoRole.titlePage => 4,
    BookPhotoRole.editionPage => 5,
    BookPhotoRole.condition => 6,
    BookPhotoRole.other => 7,
  };

  static bool _isStorePhoto(BookPhotoRole role) => switch (role) {
    BookPhotoRole.editionPage || BookPhotoRole.titlePage => false,
    _ => true,
  };

  static String _extensionForMime(String mimeType) => switch (mimeType) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => throw WooCommerceExportException(
      'Unsupported physical photo MIME type: $mimeType.',
    ),
  };

  static void _validateImageBytes(
    List<int> bytes,
    String mimeType,
    String photoId,
  ) {
    final valid = switch (mimeType) {
      'image/jpeg' =>
        bytes.length >= 3 &&
            bytes[0] == 0xff &&
            bytes[1] == 0xd8 &&
            bytes[2] == 0xff,
      'image/png' =>
        bytes.length >= 8 &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4e &&
            bytes[3] == 0x47 &&
            bytes[4] == 0x0d &&
            bytes[5] == 0x0a &&
            bytes[6] == 0x1a &&
            bytes[7] == 0x0a,
      'image/webp' =>
        bytes.length >= 12 &&
            ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
            ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP',
      _ => false,
    };
    if (!valid) {
      throw WooCommerceExportException(
        'Photo $photoId does not contain valid $mimeType data.',
      );
    }
  }

  static String _instructions({
    required int exportedCount,
    required int imageCount,
    required int skippedCount,
    required String storeCurrency,
  }) =>
      '''WooCommerce draft import handoff
================================

This package contains $exportedCount product row(s) and $imageCount physical-copy image(s).
$skippedCount catalogue record(s) were skipped. See export_report.json for details.
Prices are in $storeCurrency; confirm that this matches the WooCommerce store currency.

1. Extract this ZIP on the computer.
2. In WordPress, open Media > Add New and upload every file from the images folder.
   Keep the filenames unchanged and wait for every upload to finish.
3. In WooCommerce, open Products > Import and choose woocommerce_products.csv.
4. Review the column mapping, especially SKU, Images, Regular price, Stock,
   ISBN, Condition, and the physical_copy_id meta field. Then run the importer.
5. Every product row has Published = -1, so review its details and physical-copy
   photos while it is a draft. Publish it manually only when it is correct.

The first filename in each Images cell is the front-cover photo when one was
captured. No online/reference cover images or marketplace data are included.
''';

  static const List<dynamic> _headers = [
    'Type',
    'SKU',
    'Name',
    'Published',
    'Visibility in catalog',
    'Description',
    'In stock?',
    'Stock',
    'Backorders allowed?',
    'Sold individually?',
    'Regular price',
    'Images',
    'Attribute 1 name',
    'Attribute 1 value(s)',
    'Attribute 1 visible',
    'Attribute 1 global',
    'Attribute 2 name',
    'Attribute 2 value(s)',
    'Attribute 2 visible',
    'Attribute 2 global',
    'Meta: physical_copy_id',
  ];
}
