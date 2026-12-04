import 'package:uuid/uuid.dart';

import '../models/book_copy.dart';
import '../models/isbn_identifier.dart';
import 'app_database.dart';
import 'legacy_catalogue_source.dart';

typedef LegacyCatalogueReader = Future<List<Map<String, Object?>>> Function();

class LegacyMigrationReport {
  const LegacyMigrationReport({
    required this.imported,
    required this.skipped,
    required this.warnings,
  });

  final int imported;
  final int skipped;
  final List<String> warnings;
}

class LegacyCatalogueMigrator {
  LegacyCatalogueMigrator(
    this.repository, {
    Uuid uuid = const Uuid(),
    LegacyCatalogueReader reader = readLegacyCatalogue,
  }) : _uuid = uuid,
       _reader = reader;

  static const _migrationKey = 'legacy_books_json_v1';

  final BookRepository repository;
  final Uuid _uuid;
  final LegacyCatalogueReader _reader;

  Future<LegacyMigrationReport> runOnce() async {
    if (await repository.getSetting(_migrationKey) == 'complete') {
      return const LegacyMigrationReport(imported: 0, skipped: 0, warnings: []);
    }

    final rows = await _reader();
    var imported = 0;
    var skipped = 0;
    final warnings = <String>[];
    final books = <BookCopy>[];

    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final identifier = IsbnIdentifier.tryParse(row['barcode']?.toString());
      if (identifier == null || !identifier.isIsbn) {
        skipped++;
        warnings.add('Legacy row ${index + 1} has an invalid ISBN.');
        continue;
      }

      final timestamp =
          DateTime.tryParse(row['timestamp']?.toString() ?? '') ??
          DateTime.now();
      final quantity = int.tryParse(row['count']?.toString() ?? '') ?? 1;
      final book = BookCopy.fromIdentifier(
        id: _uuid.v4(),
        identifier: identifier,
        now: timestamp,
        location: row['location']?.toString() ?? '',
        quantity: quantity,
        notes: row['note']?.toString() ?? '',
      );
      books.add(book);
      imported++;
    }

    // Insert every row and the marker in one transaction. If an individual
    // write fails, neither a partial import nor a false "complete" marker is
    // left behind, so the untouched legacy file can be retried safely.
    final didImport = await repository.runTransaction((transaction) async {
      if (await transaction.getSetting(_migrationKey) == 'complete') {
        return false;
      }
      for (final book in books) {
        await transaction.saveBook(book);
      }
      await transaction.setSetting(_migrationKey, 'complete');
      return true;
    });

    if (!didImport) {
      return const LegacyMigrationReport(imported: 0, skipped: 0, warnings: []);
    }

    return LegacyMigrationReport(
      imported: imported,
      skipped: skipped,
      warnings: List.unmodifiable(warnings),
    );
  }
}
