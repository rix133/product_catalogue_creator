import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/controllers/catalogue_controller.dart';
import 'package:product_catalogue_creator/data/app_database.dart';
import 'package:product_catalogue_creator/data/legacy_catalogue_migrator.dart';
import 'package:product_catalogue_creator/main.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/models/catalogue_workspace.dart';
import 'package:product_catalogue_creator/models/collectible_risk.dart';
import 'package:product_catalogue_creator/screens/book_editor_screen.dart';
import 'package:product_catalogue_creator/screens/home_screen.dart';
import 'package:product_catalogue_creator/services/collectible_risk_classifier.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_lookup_service.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_provider.dart';

void main() {
  testWidgets(
    'manual ISBN dialog keeps typed input on error and flags 9780747532743 immediately',
    (tester) async {
      final repository = _FakeBookRepository();
      final controller = _createController(
        repository: repository,
        provider: _FakeMetadataProvider(),
        watchlist: const [
          CollectibleWatchlistEntry(
            priority: 'RED',
            title: "Harry Potter and the Philosopher's Stone",
            author: 'J. K. Rowling',
            publisherYear: 'Bloomsbury, 1997',
            isbn10: '0747532745',
            isbn13: '9780747532743',
            valuableState: 'UK paperback 1st/1st',
            screeningValue: 'Several thousand EUR',
            manualCheck: 'Check full number line ending in 1.',
            source: 'test',
            presentInOldScans: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MyApp(home: HomeScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Type ISBN'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, '9780747532740');
      await tester.pump();
      await tester.tap(find.text('Add book'));
      await tester.pump();

      // Dialog stays open so the user can fix the mistyped digit.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Not a valid ISBN yet'), findsOneWidget);
      expect(repository.books, isEmpty);

      await tester.enterText(find.byType(TextField).last, '9780747532743');
      await tester.pump();
      expect(find.text('Valid ISBN: 9780747532743'), findsOneWidget);

      await tester.tap(find.text('Add book'));
      await tester.pumpAndSettle();

      // High-risk scan immediately alerts the user before they move on.
      expect(find.text('HIGH-VALUE VARIANT POSSIBLE'), findsAtLeastNWidgets(1));
      expect(find.text('Inspect & edit now'), findsOneWidget);

      await tester.tap(find.text('Inspect & edit now'));
      await tester.pumpAndSettle();

      expect(find.text('Prepare book listing'), findsOneWidget);
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'editor saves drafts with empty title and fills missing metadata online',
    (tester) async {
      final repository = _FakeBookRepository();
      final provider = _FakeMetadataProvider(
        metadataByIsbn: {
          '9780306406157': BookMetadata(
            isbn: '9780306406157',
            title: 'Fetched Reference Title',
            authors: const ['Ada Example'],
            publisher: 'Example House',
            provenance: {
              BookMetadataField.title: MetadataProvenance(
                providerId: 'fake',
                providerLabel: 'Open Library',
                sourceUri: Uri.https('openlibrary.org', '/isbn/9780306406157'),
                retrievedAt: DateTime.utc(2026, 12, 4),
              ),
            },
          ),
        },
      );
      final controller = _createController(
        repository: repository,
        provider: provider,
      );
      await controller.initialize();

      // Start with an offline draft that has no title yet.
      final draft = BookCopy(
        id: 'copy-offline-1',
        sku: 'BOOK-OFFLINE1',
        rawBarcode: '9780306406157',
        isbn13: '9780306406157',
        createdAt: DateTime.utc(2026, 12, 4),
        updatedAt: DateTime.utc(2026, 12, 4),
      );
      await repository.saveBook(draft);

      await tester.pumpWidget(
        MyApp(
          home: BookEditorScreen(book: draft, controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Even with an empty title, "Fill missing details online" works!
      final fillButton = find.text('Fill missing details online');
      await tester.ensureVisible(fillButton);
      await tester.pumpAndSettle();
      await tester.tap(fillButton);
      await tester.pumpAndSettle();

      expect(find.text('Fetched Reference Title'), findsAtLeastNWidgets(1));
      expect(find.text('Ada Example'), findsOneWidget);
      expect(find.text('Example House'), findsOneWidget);
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'home screen supports search, filter chips, and switching to export tab',
    (tester) async {
      final repository = _FakeBookRepository();
      final controller = _createController(
        repository: repository,
        provider: _FakeMetadataProvider(),
      );

      final normalBook = BookCopy(
        id: 'copy-normal',
        sku: 'BOOK-NORM1',
        rawBarcode: '9780306406157',
        isbn13: '9780306406157',
        title: 'Everyday Architecture',
        location: 'Shelf B2',
        createdAt: DateTime.utc(2026, 12, 4),
        updatedAt: DateTime.utc(2026, 12, 4),
      );
      await repository.saveBook(normalBook);

      await tester.pumpWidget(MyApp(home: HomeScreen(controller: controller)));
      await tester.pumpAndSettle();

      expect(find.text('Everyday Architecture'), findsOneWidget);
      expect(find.text('Shelf: Shelf B2'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Search your books'),
        'nonexistent',
      );
      await tester.pump();
      expect(find.text('No books match this filter'), findsOneWidget);

      final showAllButton = find.text('Show all books');
      await tester.ensureVisible(showAllButton);
      await tester.pumpAndSettle();
      await tester.tap(showAllButton);
      await tester.pumpAndSettle();
      expect(find.text('Everyday Architecture'), findsOneWidget);

      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(
        find.text('1. Send simple list to your computer (CSV)'),
        findsOneWidget,
      );
      expect(
        find.text('2. Full backup with photos (Catalogue ZIP)'),
        findsOneWidget,
      );
      expect(find.text('3. Export for WooCommerce store'), findsOneWidget);
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'switching to Test mode isolates sample books from the Real library',
    (tester) async {
      final realRepo = _FakeBookRepository();
      final testRepo = _FakeBookRepository();

      await tester.pumpWidget(
        MyApp(
          home: HomeScreen(
            controllerFactory: (workspace) => _createController(
              repository: workspace.isTest ? testRepo : realRepo,
              provider: _FakeMetadataProvider(),
              workspace: workspace,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Empty real library offers a safe practice entry point.
      final tryTestButton = find.text('Try Test mode first');
      expect(tryTestButton, findsOneWidget);
      await tester.ensureVisible(tryTestButton);
      await tester.pumpAndSettle();
      await tester.tap(tryTestButton);
      await tester.pumpAndSettle();

      expect(find.text('TEST MODE — Safe practice database'), findsOneWidget);

      final loadSamplesButton = find.text('Load 3 sample books');
      await tester.ensureVisible(loadSamplesButton);
      await tester.pumpAndSettle();
      await tester.tap(loadSamplesButton);
      await tester.pumpAndSettle();

      expect(testRepo.books, hasLength(3));
      expect(realRepo.books, isEmpty);

      // Switch back to Real library and confirm it is still completely untouched.
      final switchBackButton = find.text('Switch to Real library');
      await tester.ensureVisible(switchBackButton);
      await tester.pumpAndSettle();
      await tester.tap(switchBackButton);
      await tester.pumpAndSettle();

      expect(find.text('TEST MODE — Safe practice database'), findsNothing);
      expect(find.text('No books in your Real library yet'), findsOneWidget);
      expect(realRepo.books, isEmpty);
      expect(testRepo.books, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );
}

CatalogueController _createController({
  required _FakeBookRepository repository,
  required BookMetadataProvider provider,
  CatalogueWorkspace workspace = CatalogueWorkspace.real,
  List<CollectibleWatchlistEntry> watchlist = const [],
}) => CatalogueController(
  repository: repository,
  metadataLookup: BookMetadataLookupService([provider]),
  riskLoader: () async =>
      CollectibleRiskClassifier(watchlist: watchlist, heuristicRules: const []),
  workspace: workspace,
  legacyMigration: () async =>
      const LegacyMigrationReport(imported: 0, skipped: 0, warnings: []),
);

class _FakeMetadataProvider implements BookMetadataProvider {
  _FakeMetadataProvider({this.metadataByIsbn = const {}});

  final Map<String, BookMetadata> metadataByIsbn;

  @override
  String get providerId => 'fake';

  @override
  Future<BookMetadata?> lookup(String canonicalIsbn) async =>
      metadataByIsbn[canonicalIsbn];
}

class _FakeBookRepository implements BookRepository {
  final Map<String, BookCopy> books = {};
  final Map<String, BookPhoto> photos = {};
  final Map<String, String> settings = {};
  final _booksController = StreamController<List<BookCopy>>.broadcast();
  final _photosController =
      StreamController<Map<String, List<BookPhoto>>>.broadcast();

  void _emitBooks() => _booksController.add(books.values.toList());
  void _emitPhotos() {
    final grouped = <String, List<BookPhoto>>{};
    for (final photo in photos.values) {
      grouped.putIfAbsent(photo.bookId, () => []).add(photo);
    }
    _photosController.add(grouped);
  }

  @override
  Future<void> clearAll() async {
    books.clear();
    photos.clear();
    _emitBooks();
    _emitPhotos();
  }

  @override
  Future<void> deleteBook(String id) async {
    books.remove(id);
    photos.removeWhere((_, p) => p.bookId == id);
    _emitBooks();
    _emitPhotos();
  }

  @override
  Future<void> deletePhoto(String id) async {
    photos.remove(id);
    _emitPhotos();
  }

  @override
  Future<Map<String, List<BookPhoto>>> getAllPhotos() async {
    final grouped = <String, List<BookPhoto>>{};
    for (final photo in photos.values) {
      grouped.putIfAbsent(photo.bookId, () => []).add(photo);
    }
    return grouped;
  }

  @override
  Future<BookCopy?> getBook(String id) async => books[id];

  @override
  Future<List<BookCopy>> getBooks() async => books.values.toList();

  @override
  Future<List<BookPhoto>> getPhotos(String bookId) async =>
      photos.values.where((p) => p.bookId == bookId).toList();

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> mergeCatalogue(
    List<BookCopy> incoming,
    Map<String, List<BookPhoto>> incomingPhotos,
  ) async {
    for (final book in incoming) {
      books[book.id] = book;
    }
    for (final group in incomingPhotos.values) {
      for (final photo in group) {
        photos[photo.id] = photo;
      }
    }
    _emitBooks();
    _emitPhotos();
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(BookRepository repository) action,
  ) => action(this);

  @override
  Future<void> saveBook(BookCopy book) async {
    books[book.id] = book;
    _emitBooks();
  }

  @override
  Future<void> savePhoto(BookPhoto photo) async {
    photos[photo.id] = photo;
    _emitPhotos();
  }

  @override
  Future<void> setSetting(String key, String value) async =>
      settings[key] = value;

  @override
  Stream<Map<String, List<BookPhoto>>> watchAllPhotos() async* {
    yield await getAllPhotos();
    yield* _photosController.stream;
  }

  @override
  Stream<List<BookCopy>> watchBooks() async* {
    yield books.values.toList();
    yield* _booksController.stream;
  }
}
