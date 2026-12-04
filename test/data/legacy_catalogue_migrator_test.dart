import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/data/app_database.dart';
import 'package:product_catalogue_creator/data/legacy_catalogue_migrator.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => database.close());

  test('imports valid legacy rows once and reports invalid rows', () async {
    final repository = DriftBookRepository(database);
    var readCount = 0;
    final migrator = LegacyCatalogueMigrator(
      repository,
      reader: () async {
        readCount++;
        return [
          {
            'barcode': '9780747532743',
            'location': 'Shelf A',
            'count': '2',
            'note': 'Old note',
            'timestamp': '2024-05-06T07:08:09.000Z',
          },
          {'barcode': 'not-an-isbn', 'location': 'Shelf B'},
        ];
      },
    );

    final first = await migrator.runOnce();

    expect(first.imported, 1);
    expect(first.skipped, 1);
    expect(first.warnings, hasLength(1));
    final imported = (await repository.getBooks()).single;
    expect(imported.isbn13, '9780747532743');
    expect(imported.location, 'Shelf A');
    expect(imported.quantity, 2);
    expect(imported.notes, 'Old note');
    expect(imported.createdAt, DateTime.utc(2024, 5, 6, 7, 8, 9));

    final second = await migrator.runOnce();

    expect(second.imported, 0);
    expect(second.skipped, 0);
    expect(readCount, 1);
    expect(await repository.getBooks(), hasLength(1));
  });

  test(
    'failed legacy write rolls back all rows and remains retryable',
    () async {
      final repository = _FailingRepository(database);
      final rows = [
        {'barcode': '9780747532743', 'timestamp': '2024-05-06T07:08:09.000Z'},
        {'barcode': '9780306406157', 'timestamp': '2024-05-07T07:08:09.000Z'},
      ];
      final migrator = LegacyCatalogueMigrator(
        repository,
        reader: () async => rows,
      );

      await expectLater(migrator.runOnce(), throwsStateError);
      expect(await repository.getBooks(), isEmpty);
      expect(await repository.getSetting('legacy_books_json_v1'), isNull);

      repository.failWrites = false;
      final retried = await migrator.runOnce();

      expect(retried.imported, 2);
      expect(await repository.getBooks(), hasLength(2));
      expect(await repository.getSetting('legacy_books_json_v1'), 'complete');
    },
  );
}

class _FailingRepository extends DriftBookRepository {
  _FailingRepository(super.database);

  bool failWrites = true;
  int _writeAttempts = 0;

  @override
  Future<void> saveBook(BookCopy book) {
    _writeAttempts++;
    if (failWrites && _writeAttempts == 2) {
      throw StateError('Simulated storage failure');
    }
    return super.saveBook(book);
  }
}
