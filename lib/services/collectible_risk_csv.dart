import 'package:csv/csv.dart';

import '../models/collectible_risk.dart';
import '../models/isbn_identifier.dart';

class CollectibleWatchlistCsvParser {
  const CollectibleWatchlistCsvParser();

  List<CollectibleWatchlistEntry> parse(String csvSource) {
    final table = _CsvTable.parse(csvSource, const {
      'priority',
      'title',
      'author',
      'publisher_year',
      'isbn10',
      'isbn13_ean',
      'valuable_state',
      'screening_value',
      'manual_check',
      'source',
      'present_in_old_scans',
    });

    return [
      for (var index = 0; index < table.rows.length; index++)
        _parseRow(table, table.rows[index], index + 2),
    ];
  }

  CollectibleWatchlistEntry _parseRow(
    _CsvTable table,
    List<dynamic> row,
    int lineNumber,
  ) {
    try {
      final priority = table.value(row, 'priority');
      CollectibleRiskLevel.fromCsv(priority);

      final isbn10 = table.value(row, 'isbn10').toUpperCase();
      final isbn13 = table.value(row, 'isbn13_ean');
      final parsed13 = IsbnIdentifier.parse(isbn13);
      if (parsed13.isbn13 != isbn13) {
        throw FormatException('isbn13_ean is not an ISBN-13');
      }
      if (isbn10.isNotEmpty) {
        final parsed10 = IsbnIdentifier.parse(isbn10);
        if (parsed10.isbn10 != isbn10 || parsed10.isbn13 != isbn13) {
          throw FormatException(
            'ISBN-10 and ISBN-13 do not identify the same book',
          );
        }
      }

      return CollectibleWatchlistEntry(
        priority: priority,
        title: table.value(row, 'title'),
        author: table.value(row, 'author'),
        publisherYear: table.value(row, 'publisher_year'),
        isbn10: isbn10,
        isbn13: isbn13,
        valuableState: table.value(row, 'valuable_state'),
        screeningValue: table.value(row, 'screening_value'),
        manualCheck: table.value(row, 'manual_check'),
        source: table.value(row, 'source'),
        presentInOldScans: _parseBool(table.value(row, 'present_in_old_scans')),
      );
    } on FormatException catch (error) {
      throw FormatException(
        'Invalid watchlist row $lineNumber: ${error.message}',
      );
    }
  }
}

class CollectibleHeuristicsCsvParser {
  const CollectibleHeuristicsCsvParser();

  List<CollectibleHeuristicRule> parse(String csvSource) {
    final table = _CsvTable.parse(csvSource, const {
      'id',
      'enabled',
      'risk_level',
      'fields',
      'all_terms',
      'any_terms',
      'reason',
    });

    return [
      for (var index = 0; index < table.rows.length; index++)
        _parseRow(table, table.rows[index], index + 2),
    ];
  }

  CollectibleHeuristicRule _parseRow(
    _CsvTable table,
    List<dynamic> row,
    int lineNumber,
  ) {
    try {
      final id = table.value(row, 'id');
      if (id.isEmpty) throw FormatException('id is required');

      final fields = _split(
        table.value(row, 'fields'),
      ).map(_parseMetadataField).toList(growable: false);
      final allTerms = _split(
        table.value(row, 'all_terms'),
      ).map((term) => term.toLowerCase()).toList(growable: false);
      final anyTerms = _split(
        table.value(row, 'any_terms'),
      ).map((term) => term.toLowerCase()).toList(growable: false);

      if (fields.isEmpty) throw FormatException('fields is required');
      if (allTerms.isEmpty && anyTerms.isEmpty) {
        throw FormatException(
          'at least one all_terms or any_terms value is required',
        );
      }

      return CollectibleHeuristicRule(
        id: id,
        enabled: _parseBool(table.value(row, 'enabled')),
        riskLevel: CollectibleRiskLevel.fromCsv(table.value(row, 'risk_level')),
        fields: fields,
        allTerms: allTerms,
        anyTerms: anyTerms,
        reason: table.value(row, 'reason'),
      );
    } on FormatException catch (error) {
      throw FormatException(
        'Invalid heuristic row $lineNumber: ${error.message}',
      );
    }
  }

  CollectibleMetadataField _parseMetadataField(String value) {
    return switch (value.toLowerCase()) {
      'title' => CollectibleMetadataField.title,
      'author' => CollectibleMetadataField.author,
      'publisher' => CollectibleMetadataField.publisher,
      'description' => CollectibleMetadataField.description,
      _ => throw FormatException('Unknown metadata field: $value'),
    };
  }
}

class _CsvTable {
  const _CsvTable(this.headerIndexes, this.rows);

  final Map<String, int> headerIndexes;
  final List<List<dynamic>> rows;

  factory _CsvTable.parse(String source, Set<String> requiredHeaders) {
    final parsedRows = const CsvDecoder(fieldDelimiter: ',').convert(source);
    if (parsedRows.isEmpty) throw const FormatException('CSV is empty');

    final headerIndexes = <String, int>{};
    for (var index = 0; index < parsedRows.first.length; index++) {
      final header = parsedRows.first[index].toString().trim().toLowerCase();
      if (header.isNotEmpty) headerIndexes[header] = index;
    }

    final missing = requiredHeaders.difference(headerIndexes.keys.toSet());
    if (missing.isNotEmpty) {
      throw FormatException('CSV is missing headers: ${missing.join(', ')}');
    }

    return _CsvTable(headerIndexes, parsedRows.skip(1).toList(growable: false));
  }

  String value(List<dynamic> row, String header) {
    final index = headerIndexes[header]!;
    if (index >= row.length) return '';
    return row[index].toString().trim();
  }
}

bool _parseBool(String value) {
  return switch (value.trim().toLowerCase()) {
    'true' || 'yes' || '1' => true,
    'false' || 'no' || '0' || '' => false,
    _ => throw FormatException('Invalid boolean: $value'),
  };
}

List<String> _split(String value) => value
    .split('|')
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList(growable: false);
