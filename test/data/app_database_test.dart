import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/data/app_database.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/models/isbn_identifier.dart';

void main() {
  late AppDatabase database;
  late DriftBookRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = DriftBookRepository(database);
  });

  tearDown(() => database.close());

  test('updating a book preserves photos and deleting it cascades', () async {
    final book = _book(id: 'book-1', title: 'Original title');
    final photo = _photo(id: 'photo-1', bookId: book.id);
    await repository.saveBook(book);
    await repository.savePhoto(photo);

    final updated = book.copyWith(
      title: 'Corrected title',
      updatedAt: DateTime.utc(2026, 8, 2),
    );
    await repository.saveBook(updated);

    expect((await repository.getBook(book.id))?.title, 'Corrected title');
    expect(await repository.getPhotos(book.id), hasLength(1));
    expect((await repository.getPhotos(book.id)).single.bytes, [1, 2, 3]);

    await repository.deleteBook(book.id);

    expect(await repository.getBook(book.id), isNull);
    expect(await repository.getPhotos(book.id), isEmpty);
  });

  test(
    'a stable photo ID cannot be reassigned to another physical copy',
    () async {
      final first = _book(id: 'book-1');
      final second = _book(id: 'book-2');
      await repository.saveBook(first);
      await repository.saveBook(second);
      await repository.savePhoto(_photo(id: 'photo-1', bookId: first.id));

      await expectLater(
        repository.savePhoto(_photo(id: 'photo-1', bookId: second.id)),
        throwsArgumentError,
      );

      expect((await repository.getPhotos(first.id)).single.bookId, first.id);
      expect(await repository.getPhotos(second.id), isEmpty);
    },
  );

  test('merge applies only newer book revisions', () async {
    await repository.saveBook(_book(id: 'book-1', title: 'Local', revision: 2));

    await repository.mergeCatalogue([
      _book(id: 'book-1', title: 'Older import', revision: 1),
    ], const {});
    expect((await repository.getBook('book-1'))?.title, 'Local');

    await repository.mergeCatalogue([
      _book(id: 'book-1', title: 'Newer import', revision: 3),
    ], const {});
    expect((await repository.getBook('book-1'))?.title, 'Newer import');
  });

  test(
    'merge rolls back when equal book revisions have different data',
    () async {
      final local = _book(id: 'book-1', title: 'Local', revision: 2);
      await repository.saveBook(local);

      await expectLater(
        repository.mergeCatalogue([
          _book(id: 'new-book', title: 'Should roll back'),
          _book(id: 'book-1', title: 'Divergent import', revision: 2),
        ], const {}),
        throwsA(isA<CatalogueMergeConflictException>()),
      );

      expect(await repository.getBook('new-book'), isNull);
      expect((await repository.getBook('book-1'))?.title, 'Local');
    },
  );

  test('merge rejects a photo listed under the wrong book', () async {
    final book = _book(id: 'book-1');
    await repository.saveBook(book);

    await expectLater(
      repository.mergeCatalogue(const [], {
        book.id: [_photo(id: 'photo-1', bookId: 'another-book')],
      }),
      throwsFormatException,
    );

    expect(await repository.getPhotos(book.id), isEmpty);
  });
}

BookCopy _book({required String id, String title = '', int revision = 1}) {
  final now = DateTime.utc(2026, 8, 1);
  final book = BookCopy.fromIdentifier(
    id: id,
    identifier: IsbnIdentifier.parse('9780747532743'),
    now: now,
  );
  return book.copyWith(title: title, updatedAt: now, revision: revision);
}

BookPhoto _photo({required String id, required String bookId}) => BookPhoto(
  id: id,
  bookId: bookId,
  role: BookPhotoRole.front,
  fileName: '$id.jpg',
  mimeType: 'image/jpeg',
  bytes: Uint8List.fromList([1, 2, 3]),
  createdAt: DateTime.utc(2026, 8, 1),
);
