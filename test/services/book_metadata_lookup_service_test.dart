import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_lookup_service.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_provider.dart';

void main() {
  const isbn = '9780747532743';

  test('uses provider priority and fills missing metadata fields', () async {
    final primarySource = _source('primary');
    final fallbackSource = _source('fallback');
    final service = BookMetadataLookupService(<BookMetadataProvider>[
      _StubProvider(
        'primary',
        (_) async => BookMetadata(
          isbn: isbn,
          title: 'Primary title',
          provenance: <BookMetadataField, MetadataProvenance>{
            BookMetadataField.title: primarySource,
          },
        ),
      ),
      _StubProvider(
        'fallback',
        (_) async => BookMetadata(
          isbn: isbn,
          title: 'Fallback title',
          authors: const <String>['Author'],
          provenance: <BookMetadataField, MetadataProvenance>{
            BookMetadataField.title: fallbackSource,
            BookMetadataField.authors: fallbackSource,
          },
        ),
      ),
    ]);

    final result = await service.lookup(isbn);

    expect(result.metadata?.title, 'Primary title');
    expect(result.metadata?.authors, <String>['Author']);
    expect(result.failures, isEmpty);
  });

  test('continues after provider failure and exposes diagnostics', () async {
    final service = BookMetadataLookupService(<BookMetadataProvider>[
      _StubProvider('offline', (_) async => throw Exception('offline')),
      _StubProvider(
        'fallback',
        (_) async => BookMetadata(isbn: isbn, title: 'Found offline fallback'),
      ),
    ]);

    final result = await service.lookup(isbn);

    expect(result.metadata?.title, 'Found offline fallback');
    expect(result.failures, hasLength(1));
    expect(result.failures.single.providerId, 'offline');
  });

  test('signals manual entry when every provider misses', () async {
    final service = BookMetadataLookupService(<BookMetadataProvider>[
      _StubProvider('miss', (_) async => null),
    ]);

    final result = await service.lookup(isbn);

    expect(result.metadata, isNull);
    expect(result.needsManualEntry, isTrue);
  });

  test('rejects non-canonical input before invoking providers', () async {
    var invoked = false;
    final service = BookMetadataLookupService(<BookMetadataProvider>[
      _StubProvider('provider', (_) async {
        invoked = true;
        return null;
      }),
    ]);

    await expectLater(service.lookup('978-0-7475-3274-3'), throwsArgumentError);
    expect(invoked, isFalse);
  });
}

MetadataProvenance _source(String id) => MetadataProvenance(
  providerId: id,
  providerLabel: id,
  sourceUri: Uri.parse('https://example.com/$id'),
  retrievedAt: DateTime.utc(2026, 8, 27),
);

class _StubProvider implements BookMetadataProvider {
  _StubProvider(this.providerId, this.onLookup);

  @override
  final String providerId;
  final Future<BookMetadata?> Function(String isbn) onLookup;

  @override
  Future<BookMetadata?> lookup(String canonicalIsbn) => onLookup(canonicalIsbn);
}
