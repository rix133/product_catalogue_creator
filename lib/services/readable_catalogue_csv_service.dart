import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

import '../models/book_copy.dart';
import '../models/book_photo.dart';

/// Builds a human-readable UTF-8 (with BOM) CSV spreadsheet containing every
/// book in the current catalogue—including drafts—so the user can email or
/// share one file to open directly in Excel, LibreOffice Calc, or Google Sheets.
class ReadableCatalogueCsvService {
  const ReadableCatalogueCsvService();

  Uint8List exportCsv({
    required List<BookCopy> copies,
    required Map<String, List<BookPhoto>> photosByBook,
  }) {
    final sorted = [...copies]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final rows = <List<dynamic>>[_headers];
    for (final book in sorted) {
      final photoCount = photosByBook[book.id]?.length ?? 0;
      rows.add([
        _safeText(book.title),
        _safeText(book.subtitle),
        _safeText(book.authorText),
        _safeText(book.publisher),
        _safeText(book.publicationDate),
        book.isbn13,
        book.isbn10 ?? '',
        _safeText(book.location),
        book.quantity,
        book.condition.label,
        book.priceMinor == null ? '' : _money(book.priceMinor!),
        book.currency,
        book.riskLevel.displayLabel,
        _safeText(book.riskReasons.join(' | ')),
        book.requiresPhysicalInspection
            ? (book.physicalInspectionComplete ? 'Yes' : 'Not yet')
            : 'Not required',
        book.listingStatus.label,
        photoCount,
        _safeText(book.notes),
        book.sku,
        _formatDate(book.createdAt),
      ]);
    }

    final csvText = Csv(addBom: true, autoDetect: false).encode(rows);
    return Uint8List.fromList(utf8.encode(csvText));
  }

  /// Guards free-text fields against accidental spreadsheet formula execution
  /// when opened in Excel or LibreOffice.
  static String _safeText(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    final first = trimmed[0];
    if (first == '=' ||
        first == '+' ||
        first == '-' ||
        first == '@' ||
        first == '\t' ||
        first == '\r') {
      return "'$trimmed";
    }
    return trimmed;
  }

  static String _money(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';

  static String _formatDate(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  static const List<String> _headers = [
    'Title',
    'Subtitle',
    'Author(s)',
    'Publisher',
    'Publication Date',
    'ISBN-13',
    'ISBN-10',
    'Shelf / Location',
    'Quantity',
    'Condition',
    'Your Price',
    'Currency',
    'Collectible Warning',
    'Warning Notes',
    'Inspection Completed',
    'Listing Status',
    'Photos Taken',
    'Notes',
    'SKU',
    'Added',
  ];
}
