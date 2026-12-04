import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';

void main() {
  const isbn = '9780747532743';
  final openLibrary = MetadataProvenance(
    providerId: 'open_library',
    providerLabel: 'Open Library',
    sourceUri: Uri.parse('https://openlibrary.org/isbn/$isbn'),
    retrievedAt: DateTime.utc(2026, 8, 27),
  );
  final googleBooks = MetadataProvenance(
    providerId: 'google_books',
    providerLabel: 'Google Books',
    sourceUri: Uri.parse('https://books.google.com/books?id=test'),
    retrievedAt: DateTime.utc(2026, 8, 27, 1),
  );

  test('mergeMissing preserves primary facts and fills absent fields', () {
    final primary = BookMetadata(
      isbn: isbn,
      title: "Harry Potter and the Philosopher's Stone",
      provenance: <BookMetadataField, MetadataProvenance>{
        BookMetadataField.title: openLibrary,
      },
    );
    final fallback = BookMetadata(
      isbn: isbn,
      title: 'A lower-priority title',
      authors: const <String>['J. K. Rowling'],
      publisher: 'Bloomsbury',
      provenance: <BookMetadataField, MetadataProvenance>{
        BookMetadataField.title: googleBooks,
        BookMetadataField.authors: googleBooks,
        BookMetadataField.publisher: googleBooks,
      },
    );

    final merged = primary.mergeMissing(fallback);

    expect(merged.title, primary.title);
    expect(merged.authors, <String>['J. K. Rowling']);
    expect(merged.publisher, 'Bloomsbury');
    expect(
      merged.provenanceFor(BookMetadataField.title)?.providerId,
      'open_library',
    );
    expect(
      merged.provenanceFor(BookMetadataField.authors)?.providerId,
      'google_books',
    );
    expect(merged.sourceIds, <String>{'open_library', 'google_books'});
  });

  test('mergeMissing rejects metadata for a different ISBN', () {
    final primary = BookMetadata(isbn: isbn);

    expect(
      () => primary.mergeMissing(BookMetadata(isbn: '9780747532699')),
      throwsArgumentError,
    );
  });

  test('metadata collections cannot be mutated after construction', () {
    final metadata = BookMetadata(
      isbn: isbn,
      authors: const <String>['J. K. Rowling'],
      provenance: <BookMetadataField, MetadataProvenance>{
        BookMetadataField.authors: openLibrary,
      },
    );

    expect(() => metadata.authors.add('Someone else'), throwsUnsupportedError);
    expect(() => metadata.provenance.clear(), throwsUnsupportedError);
  });
}
