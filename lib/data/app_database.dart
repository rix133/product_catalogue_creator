import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../models/book_copy.dart';
import '../models/book_photo.dart';

part 'app_database.g.dart';

@DataClassName('StoredBookRow')
class StoredBooks extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('StoredPhotoRow')
class StoredPhotos extends Table {
  TextColumn get id => text()();
  TextColumn get bookId =>
      text().references(StoredBooks, #id, onDelete: KeyAction.cascade)();
  TextColumn get role => text()();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  BlobColumn get bytes => blob()();
  TextColumn get caption => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('StoredSettingRow')
class StoredSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [StoredBooks, StoredPhotos, StoredSettings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor, String databaseName = 'book_catalogue'])
    : super(
        executor ??
            driftDatabase(
              name: databaseName,
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

abstract interface class BookRepository {
  Stream<List<BookCopy>> watchBooks();

  Future<List<BookCopy>> getBooks();

  Future<BookCopy?> getBook(String id);

  Future<void> saveBook(BookCopy book);

  Future<void> deleteBook(String id);

  Future<void> clearAll();

  Future<List<BookPhoto>> getPhotos(String bookId);

  Future<Map<String, List<BookPhoto>>> getAllPhotos();

  Stream<Map<String, List<BookPhoto>>> watchAllPhotos();

  Future<void> savePhoto(BookPhoto photo);

  Future<void> deletePhoto(String id);

  Future<String?> getSetting(String key);

  Future<void> setSetting(String key, String value);

  /// Runs [action] atomically against this repository.
  ///
  /// The callback receives the transaction-bound repository. Callers must use
  /// that value for every operation that belongs to the transaction.
  Future<T> runTransaction<T>(
    Future<T> Function(BookRepository repository) action,
  );

  Future<void> mergeCatalogue(
    List<BookCopy> books,
    Map<String, List<BookPhoto>> photos,
  );
}

/// An incoming catalogue item has the same stable ID and revision as a local
/// item, but different content. The repository preserves the local catalogue
/// and rolls the entire merge back instead of guessing which copy is newer.
class CatalogueMergeConflictException implements Exception {
  const CatalogueMergeConflictException(this.message);

  final String message;

  @override
  String toString() => 'Catalogue merge conflict: $message';
}

class DriftBookRepository implements BookRepository {
  DriftBookRepository(this.database);

  final AppDatabase database;

  @override
  Stream<List<BookCopy>> watchBooks() {
    final query = database.select(database.storedBooks)
      ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]);
    return query.watch().map(
      (rows) => rows.map(_bookFromRow).toList(growable: false),
    );
  }

  @override
  Future<List<BookCopy>> getBooks() async {
    final query = database.select(database.storedBooks)
      ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]);
    return (await query.get()).map(_bookFromRow).toList(growable: false);
  }

  @override
  Future<BookCopy?> getBook(String id) async {
    final query = database.select(database.storedBooks)
      ..where((row) => row.id.equals(id));
    final row = await query.getSingleOrNull();
    return row == null ? null : _bookFromRow(row);
  }

  @override
  Future<void> saveBook(BookCopy book) async {
    // SQLite REPLACE first deletes the existing row. Because photos reference
    // books with ON DELETE CASCADE, REPLACE would erase every physical-copy
    // photo whenever a book was edited. A true UPSERT keeps the parent row and
    // its photos intact.
    await database
        .into(database.storedBooks)
        .insertOnConflictUpdate(
          StoredBooksCompanion.insert(
            id: book.id,
            payload: jsonEncode(book.toJson()),
            createdAt: book.createdAt,
            updatedAt: book.updatedAt,
          ),
        );
  }

  @override
  Future<void> deleteBook(String id) async {
    await (database.delete(
      database.storedBooks,
    )..where((row) => row.id.equals(id))).go();
  }

  @override
  Future<void> clearAll() => database.transaction(() async {
    await database.delete(database.storedPhotos).go();
    await database.delete(database.storedBooks).go();
  });

  @override
  Future<List<BookPhoto>> getPhotos(String bookId) async {
    final query = database.select(database.storedPhotos)
      ..where((row) => row.bookId.equals(bookId))
      ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]);
    return (await query.get()).map(_photoFromRow).toList(growable: false);
  }

  @override
  Future<Map<String, List<BookPhoto>>> getAllPhotos() async {
    final query = database.select(database.storedPhotos)
      ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]);
    return _groupPhotos(await query.get());
  }

  @override
  Stream<Map<String, List<BookPhoto>>> watchAllPhotos() {
    final query = database.select(database.storedPhotos)
      ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]);
    return query.watch().map(_groupPhotos);
  }

  Map<String, List<BookPhoto>> _groupPhotos(List<StoredPhotoRow> rows) {
    final result = <String, List<BookPhoto>>{};
    for (final row in rows) {
      result.putIfAbsent(row.bookId, () => []).add(_photoFromRow(row));
    }
    return {
      for (final entry in result.entries)
        entry.key: List<BookPhoto>.unmodifiable(entry.value),
    };
  }

  @override
  Future<void> savePhoto(BookPhoto photo) async {
    final existing = await _getPhotoRow(photo.id);
    if (existing != null && existing.bookId != photo.bookId) {
      throw ArgumentError.value(
        photo.id,
        'photo.id',
        'A physical-copy photo cannot be moved to another book.',
      );
    }

    await database
        .into(database.storedPhotos)
        .insertOnConflictUpdate(
          StoredPhotosCompanion.insert(
            id: photo.id,
            bookId: photo.bookId,
            role: photo.role.name,
            fileName: photo.fileName,
            mimeType: photo.mimeType,
            bytes: photo.bytes,
            caption: Value(photo.caption),
            createdAt: photo.createdAt,
          ),
        );
  }

  @override
  Future<void> deletePhoto(String id) async {
    await (database.delete(
      database.storedPhotos,
    )..where((row) => row.id.equals(id))).go();
  }

  @override
  Future<String?> getSetting(String key) async {
    final query = database.select(database.storedSettings)
      ..where((row) => row.key.equals(key));
    return (await query.getSingleOrNull())?.value;
  }

  @override
  Future<void> setSetting(String key, String value) async {
    await database
        .into(database.storedSettings)
        .insertOnConflictUpdate(
          StoredSettingsCompanion.insert(key: key, value: value),
        );
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(BookRepository repository) action,
  ) => database.transaction(() => action(this));

  @override
  Future<void> mergeCatalogue(
    List<BookCopy> books,
    Map<String, List<BookPhoto>> photos,
  ) => database.transaction(() async {
    for (final incoming in books) {
      final current = await getBook(incoming.id);
      if (current == null || incoming.revision > current.revision) {
        await saveBook(incoming);
      } else if (incoming.revision == current.revision &&
          !_jsonValuesEqual(incoming.toJson(), current.toJson())) {
        throw CatalogueMergeConflictException(
          'Book ${incoming.id} has revision ${incoming.revision} both '
          'locally and in the imported bundle, but the contents differ.',
        );
      }
    }

    for (final entry in photos.entries) {
      if (await getBook(entry.key) == null) {
        throw FormatException('Photos refer to missing book ${entry.key}.');
      }

      for (final photo in entry.value) {
        if (photo.bookId != entry.key) {
          throw FormatException(
            'Photo ${photo.id} belongs to ${photo.bookId}, not the '
            'catalogue entry ${entry.key}.',
          );
        }

        final existing = await _getPhotoRow(photo.id);
        if (existing == null) {
          await savePhoto(photo);
        } else if (!_photoMatchesRow(photo, existing)) {
          throw CatalogueMergeConflictException(
            'Photo ${photo.id} already exists with different content.',
          );
        }
      }
    }
  });

  Future<StoredPhotoRow?> _getPhotoRow(String id) {
    final query = database.select(database.storedPhotos)
      ..where((row) => row.id.equals(id));
    return query.getSingleOrNull();
  }

  bool _photoMatchesRow(BookPhoto photo, StoredPhotoRow row) =>
      photo.bookId == row.bookId &&
      photo.role.name == row.role &&
      photo.fileName == row.fileName &&
      photo.mimeType == row.mimeType &&
      photo.caption == row.caption &&
      photo.createdAt == row.createdAt &&
      _bytesEqual(photo.bytes, row.bytes);

  bool _bytesEqual(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  bool _jsonValuesEqual(Object? left, Object? right) {
    if (identical(left, right) || left == right) return true;
    if (left is List<Object?> && right is List<Object?>) {
      if (left.length != right.length) return false;
      for (var index = 0; index < left.length; index++) {
        if (!_jsonValuesEqual(left[index], right[index])) return false;
      }
      return true;
    }
    if (left is Map<Object?, Object?> && right is Map<Object?, Object?>) {
      if (left.length != right.length ||
          left.keys.any((key) => !right.containsKey(key))) {
        return false;
      }
      return left.entries.every(
        (entry) => _jsonValuesEqual(entry.value, right[entry.key]),
      );
    }
    return false;
  }

  BookCopy _bookFromRow(StoredBookRow row) => BookCopy.fromJson(
    (jsonDecode(row.payload) as Map<Object?, Object?>).map(
      (key, value) => MapEntry(key.toString(), value),
    ),
  );

  BookPhoto _photoFromRow(StoredPhotoRow row) => BookPhoto(
    id: row.id,
    bookId: row.bookId,
    role: BookPhoto.roleFromName(row.role),
    fileName: row.fileName,
    mimeType: row.mimeType,
    bytes: Uint8List.fromList(row.bytes),
    caption: row.caption,
    createdAt: row.createdAt,
  );
}
