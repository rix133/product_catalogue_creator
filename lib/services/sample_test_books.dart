import 'package:uuid/uuid.dart';

import '../models/book_copy.dart';
import '../models/isbn_identifier.dart';

/// Sample books loaded only into the isolated Test/Practice database so the
/// user can explore normal records, watchlist warnings, and heuristic checks
/// before scanning real inventory.
List<BookCopy> buildSampleTestBooks({
  required DateTime now,
  String currency = 'EUR',
  Uuid uuid = const Uuid(),
}) {
  final ordinary =
      BookCopy.fromIdentifier(
        id: uuid.v4(),
        identifier: IsbnIdentifier.parse('9780500203774'),
        now: now.subtract(const Duration(minutes: 3)),
        location: 'Practice Shelf 1',
        notes: 'Sample ordinary art book for testing edits and CSV export.',
        currency: currency,
      ).copyWith(
        title: 'Design of the 20th Century (Sample)',
        authors: const ['Charlotte Fiell', 'Peter Fiell'],
        publisher: 'Thames & Hudson',
        publicationDate: '1999',
        language: 'English',
        format: 'Paperback',
        condition: BookCondition.veryGood,
        priceMinor: 1850,
        updatedAt: now.subtract(const Duration(minutes: 3)),
        revision: 1,
      );

  final highValueWatchlist =
      BookCopy.fromIdentifier(
        id: uuid.v4(),
        identifier: IsbnIdentifier.parse('9780747532743'),
        now: now.subtract(const Duration(minutes: 2)),
        location: 'Practice Shelf 1',
        notes:
            'Sample watchlist book. Check copyright page and full number line 10 9 8 7 6 5 4 3 2 1.',
        currency: currency,
      ).copyWith(
        title: "Harry Potter and the Philosopher's Stone (Sample)",
        authors: const ['J. K. Rowling'],
        publisher: 'Bloomsbury',
        publicationDate: '1997',
        language: 'English',
        format: 'Paperback',
        updatedAt: now.subtract(const Duration(minutes: 2)),
        revision: 1,
      );

  final heuristicArtBook =
      BookCopy.fromIdentifier(
        id: uuid.v4(),
        identifier: IsbnIdentifier.parse('9783822863947'),
        now: now.subtract(const Duration(minutes: 1)),
        location: 'Practice Shelf 2',
        notes: 'Sample TASCHEN SUMO collector edition. Sealed in shrink-wrap.',
        currency: currency,
      ).copyWith(
        title: 'Helmut Newton: SUMO (Sample)',
        authors: const ['Helmut Newton'],
        publisher: 'TASCHEN',
        publicationDate: '1999',
        language: 'English / German / French',
        format: 'Hardcover',
        updatedAt: now.subtract(const Duration(minutes: 1)),
        revision: 1,
      );

  return [ordinary, highValueWatchlist, heuristicArtBook];
}
