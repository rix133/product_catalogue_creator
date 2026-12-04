import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/services/catalogue_bundle_service.dart';

void main() {
  final createdAt = DateTime.utc(2026, 8, 31, 12);
  final copy = _copy(createdAt);
  final frontPhoto = _photo(
    id: 'photo-front',
    copyId: copy.id,
    role: BookPhotoRole.front,
    createdAt: createdAt,
  );
  final editionPhoto = _photo(
    id: 'photo-edition',
    copyId: copy.id,
    role: BookPhotoRole.editionPage,
    createdAt: createdAt.add(const Duration(seconds: 1)),
  );

  group('CatalogueBundleService', () {
    test('round trips copies and physical photos keyed by copy ID', () {
      const service = CatalogueBundleService();
      final bytes = service.exportBundle(
        copies: [copy],
        photos: [editionPhoto, frontPhoto],
        createdAt: createdAt,
        bundleId: 'bundle-test',
      );

      final archive = ZipDecoder().decodeBytes(bytes);
      final paths = archive.map((entry) => entry.name).toList();
      expect(
        paths,
        containsAll(<String>[
          'manifest.json',
          'catalogue.json',
          'photos/copy-1/photo-front.jpg',
          'photos/copy-1/photo-edition.jpg',
        ]),
      );
      expect(paths.where((path) => path.startsWith('photos/')), hasLength(2));

      final manifest = _jsonEntry(archive, 'manifest.json');
      expect(manifest['format'], 'book-catalogue');
      expect(manifest['schema_version'], 1);
      expect(manifest['record_count'], 1);
      final declarations = (manifest['files']! as List<Object?>)
          .cast<Map<Object?, Object?>>();
      for (final declaration in declarations) {
        final path = declaration['path']! as String;
        final payload = archive.find(path)!.readBytes()!;
        expect(declaration['size'], payload.length);
        expect(declaration['sha256'], sha256.convert(payload).toString());
      }

      final imported = service.importBundle(bytes);
      expect(imported.copiesById.keys, [copy.id]);
      expect(imported.copiesById[copy.id]!.title, copy.title);
      expect(
        imported.copiesById[copy.id]!.referenceCoverUrl,
        copy.referenceCoverUrl,
      );
      expect(imported.photosByCopyId[copy.id]!.map((photo) => photo.role), [
        BookPhotoRole.front,
        BookPhotoRole.editionPage,
      ]);
      expect(imported.photosByCopyId[copy.id]!.first.bytes, frontPhoto.bytes);
    });

    test('rejects a payload whose SHA-256 no longer matches the manifest', () {
      const service = CatalogueBundleService();
      final original = service.exportBundle(
        copies: [copy],
        photos: [frontPhoto],
        createdAt: createdAt,
      );
      final decoded = ZipDecoder().decodeBytes(original);
      final tampered = Archive();
      for (final entry in decoded) {
        final payload = entry.readBytes()!.toList();
        if (entry.name == 'catalogue.json') {
          payload[payload.length - 1] ^= 1;
        }
        tampered.addFile(ArchiveFile.bytes(entry.name, payload));
      }

      expect(
        () => service.importBundle(ZipEncoder().encodeBytes(tampered)),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('SHA-256 mismatch'),
          ),
        ),
      );
    });

    test('rejects path traversal, absolute, drive, and backslash paths', () {
      const service = CatalogueBundleService();
      final unsafeBundles = <Uint8List>[
        _zip({
          '../evil.txt': [1],
        }),
        _zip({
          '/evil.txt': [1],
        }),
        _zip({
          'C:/evil.txt': [1],
        }),
        _renamedZip('safe/name.txt', 'safe\\name.txt'),
      ];

      for (final bundle in unsafeBundles) {
        expect(
          () => service.importBundle(bundle),
          throwsA(
            isA<CatalogueBundleException>().having(
              (error) => error.message,
              'message',
              contains('Unsafe archive path'),
            ),
          ),
        );
      }
    });

    test('rejects duplicate archive paths before reading their data', () {
      final archive = Archive()
        ..addFile(ArchiveFile.bytes('one.json', [1]))
        ..addFile(ArchiveFile.bytes('two.json', [2]));
      final bytes = ZipEncoder().encodeBytes(archive);
      final duplicate = _replaceAscii(bytes, 'two.json', 'one.json');

      expect(
        () => const CatalogueBundleService().importBundle(duplicate),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('Duplicate archive path'),
          ),
        ),
      );
    });

    test('rejects unsupported schema versions and unrecognized files', () {
      final unsupportedManifest = utf8.encode(
        jsonEncode({
          'format': 'book-catalogue',
          'schema_version': 2,
          'bundle_id': 'future',
          'files': <Object?>[],
        }),
      );
      expect(
        () => const CatalogueBundleService().importBundle(
          _zip({'manifest.json': unsupportedManifest}),
        ),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('Unsupported schema version'),
          ),
        ),
      );

      final catalogueBytes = utf8.encode(
        jsonEncode({'schema_version': 1, 'copies': <Object?>[]}),
      );
      final manifestBytes = utf8.encode(
        jsonEncode({
          'format': 'book-catalogue',
          'schema_version': 1,
          'bundle_id': 'extra-file',
          'record_count': 0,
          'files': [
            {
              'path': 'catalogue.json',
              'kind': 'catalogue',
              'media_type': 'application/json',
              'size': catalogueBytes.length,
              'sha256': sha256.convert(catalogueBytes).toString(),
            },
          ],
        }),
      );
      expect(
        () => const CatalogueBundleService().importBundle(
          _zip({
            'manifest.json': manifestBytes,
            'catalogue.json': catalogueBytes,
            'unexpected.txt': utf8.encode('not allowed'),
          }),
        ),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('Unrecognized archive file'),
          ),
        ),
      );
    });

    test('enforces entry count and uncompressed size limits', () {
      expect(
        () => const CatalogueBundleService(maxEntries: 1).importBundle(
          _zip({
            'one.txt': [1],
            'two.txt': [2],
          }),
        ),
        throwsA(isA<CatalogueBundleException>()),
      );
      expect(
        () => const CatalogueBundleService(maxEntryBytes: 3).importBundle(
          _zip({
            'large.bin': [1, 2, 3, 4],
          }),
        ),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('entry limit'),
          ),
        ),
      );
      expect(
        () =>
            const CatalogueBundleService(
              maxEntryBytes: 10,
              maxUncompressedBytes: 5,
            ).importBundle(
              _zip({
                'one.bin': [1, 2, 3],
                'two.bin': [4, 5, 6],
              }),
            ),
        throwsA(
          isA<CatalogueBundleException>().having(
            (error) => error.message,
            'message',
            contains('uncompressed limit'),
          ),
        ),
      );
    });
  });
}

BookCopy _copy(DateTime now) => BookCopy(
  id: 'copy-1',
  sku: 'BOOK-COPY-1',
  rawBarcode: '9780747532743',
  isbn10: '0747532745',
  isbn13: '9780747532743',
  title: "Harry Potter and the Philosopher's Stone",
  authors: const ['J. K. Rowling'],
  publisher: 'Bloomsbury',
  referenceCoverUrl: 'https://covers.example/reference-only.jpg',
  condition: BookCondition.good,
  priceMinor: 1299,
  listingStatus: ListingStatus.ready,
  createdAt: now,
  updatedAt: now,
);

BookPhoto _photo({
  required String id,
  required String copyId,
  required BookPhotoRole role,
  required DateTime createdAt,
}) => BookPhoto(
  id: id,
  bookId: copyId,
  role: role,
  fileName: '$id.jpg',
  mimeType: 'image/jpeg',
  bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
  createdAt: createdAt,
);

Map<String, Object?> _jsonEntry(Archive archive, String path) =>
    Map<String, Object?>.from(
      jsonDecode(utf8.decode(archive.find(path)!.readBytes()!))
          as Map<Object?, Object?>,
    );

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

Uint8List _renamedZip(String original, String replacement) {
  assert(original.length == replacement.length);
  return _replaceAscii(
    _zip({
      original: [1],
    }),
    original,
    replacement,
  );
}

Uint8List _replaceAscii(Uint8List source, String from, String to) {
  final fromBytes = ascii.encode(from);
  final toBytes = ascii.encode(to);
  if (fromBytes.length != toBytes.length) {
    throw ArgumentError('ZIP filename replacements must have equal lengths.');
  }
  final result = Uint8List.fromList(source);
  var replacementCount = 0;
  for (var index = 0; index <= result.length - fromBytes.length; index++) {
    var matches = true;
    for (var offset = 0; offset < fromBytes.length; offset++) {
      if (result[index + offset] != fromBytes[offset]) {
        matches = false;
        break;
      }
    }
    if (!matches) continue;
    result.setRange(index, index + toBytes.length, toBytes);
    replacementCount++;
    index += toBytes.length - 1;
  }
  if (replacementCount < 2) {
    throw StateError('Expected to replace local and central ZIP filenames.');
  }
  return result;
}
