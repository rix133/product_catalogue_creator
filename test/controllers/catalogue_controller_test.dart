import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/controllers/catalogue_controller.dart';
import 'package:product_catalogue_creator/data/app_database.dart';
import 'package:product_catalogue_creator/data/legacy_catalogue_migrator.dart';
import 'package:product_catalogue_creator/models/book_copy.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/models/catalogue_workspace.dart';
import 'package:product_catalogue_creator/services/collectible_risk_classifier.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_lookup_service.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_provider.dart';

void main() {
  test(
    'invalid input creates no record and invokes no metadata provider',
    () async {
      final repository = _MemoryRepository();
      final provider = _MissingProvider();
      final controller = _controller(repository, provider);

      final result = await controller.addBook(barcode: 'not-an-isbn');

      expect(result, isNull);
      expect(repository.books, isEmpty);
      expect(provider.calls, 0);
      controller.dispose();
    },
  );

  test('duplicate ISBN scans create separate physical IDs and SKUs', () async {
    final repository = _MemoryRepository();
    final provider = _MissingProvider();
    final controller = _controller(repository, provider);

    final first = await controller.addBook(barcode: '9780306406157');
    final second = await controller.addBook(barcode: '9780306406157');
    await pumpEventQueue();

    expect(repository.books, hasLength(2));
    expect(first!.id, isNot(second!.id));
    expect(first.sku, isNot(second.sku));
    expect(provider.calls, 2);
    controller.dispose();
  });

  test(
    'refreshMetadata fills empty fields without overwriting user edits and reports outcome',
    () async {
      final repository = _MemoryRepository();
      final provider = _StaticProvider(
        BookMetadata(
          isbn: '9780306406157',
          title: 'Online Title',
          authors: const ['Online Author'],
          publisher: 'Online Press',
          provenance: {
            BookMetadataField.title: MetadataProvenance(
              providerId: 'static',
              providerLabel: 'Static Source',
              sourceUri: Uri.https('example.com', '/book'),
              retrievedAt: DateTime.utc(2026, 12, 4),
            ),
          },
        ),
      );
      final controller = _controller(repository, provider);
      await controller.initialize();

      final created = await controller.addBook(barcode: '9780306406157');
      await pumpEventQueue();
      expect(created, isNotNull);

      final edited = (await repository.getBook(
        created!.id,
      ))!.copyWith(title: 'My Manual Title', publisher: '');
      await controller.saveBook(edited);

      final outcome = await controller.refreshMetadata(created.id);
      final after = await repository.getBook(created.id);

      expect(outcome.status, MetadataRefreshStatus.updated);
      expect(after!.title, 'My Manual Title');
      expect(after.publisher, 'Online Press');
      expect(after.authors, ['Online Author']);
      controller.dispose();
    },
  );

  test('persists default currency preference for new books', () async {
    final repository = _MemoryRepository();
    final controller = _controller(repository, _MissingProvider());
    await controller.initialize();

    await controller.setDefaultCurrency('GBP');
    final book = await controller.addBook(barcode: '9780306406157');
    await pumpEventQueue();

    expect(controller.defaultCurrency, 'GBP');
    expect(repository.settings['default_currency'], 'GBP');
    expect(book!.currency, 'GBP');
    controller.dispose();
  });

  test('sample loading and test reset are allowed only in Test mode', () async {
    final realRepo = _MemoryRepository();
    final realController = _controller(
      realRepo,
      _MissingProvider(),
      workspace: CatalogueWorkspace.real,
    );
    await realController.initialize();
    await expectLater(realController.loadSampleTestBooks(), throwsStateError);
    await expectLater(realController.resetTestCatalogue(), throwsStateError);
    expect(realRepo.books, isEmpty);
    realController.dispose();

    final testRepo = _MemoryRepository();
    final testController = _controller(
      testRepo,
      _MissingProvider(),
      workspace: CatalogueWorkspace.test,
    );
    await testController.initialize();
    final loaded = await testController.loadSampleTestBooks();
    expect(loaded, 3);
    expect(testRepo.books, hasLength(3));

    await testController.resetTestCatalogue();
    expect(testRepo.books, isEmpty);
    testController.dispose();
  });

  test(
    'sample loading and test reset are allowed only in Test mode',
    () async {
      final realRepo = _MemoryRepository();
      final realController = _controller(
        realRepo,
        _MissingProvider(),
        workspace: CatalogueWorkspace.real,
      );
      await realController.initialize();
      await expectLater(realController.loadSampleTestBooks(), throwsStateError);
      await expectLater(realController.resetTestCatalogue(), throwsStateError);
      expect(realRepo.books, isEmpty);
      realController.dispose();

      final testRepo = _MemoryRepository();
      final testController = _controller(
        testRepo,
        _MissingProvider(),
        workspace: CatalogueWorkspace.test,
      );
      await testController.initialize();
      final loaded = await testController.loadSampleTestBooks();
      expect(loaded, 3);
      expect(testRepo.books, hasLength(3));

      await testController.resetTestCatalogue();
      expect(testRepo.books, isEmpty);
      testController.dispose();
    },
  );
}

CatalogueController _controller(
  _MemoryRepository repository,
  BookMetadataProvider provider, {
  CatalogueWorkspace workspace = CatalogueWorkspace.real,
}) => CatalogueController(
  repository: repository,
  metadataLookup: BookMetadataLookupService([provider]),
  riskLoader: () async =>
      CollectibleRiskClassifier(watchlist: const [], heuristicRules: const []),
  workspace: workspace,
  legacyMigration: () async =>
      const LegacyMigrationReport(imported: 0, skipped: 0, warnings: []),
);

class _MissingProvider implements BookMetadataProvider {
  int calls = 0;

  @override
  String get providerId => 'missing';

  @override
  Future<BookMetadata?> lookup(String canonicalIsbn) async {
    calls++;
    return null;
  }
}

class _StaticProvider implements BookMetadataProvider {
  _StaticProvider(this.metadata);

  final BookMetadata metadata;

  @override
  String get providerId => 'static';

  @override
  Future<BookMetadata?> lookup(String canonicalIsbn) async => metadata;
}

class _MemoryRepository implements BookRepository {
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
    photos.removeWhere((_, photo) => photo.bookId == id);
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
    final result = <String, List<BookPhoto>>{};
    for (final photo in photos.values) {
      result.putIfAbsent(photo.bookId, () => []).add(photo);
    }
    return result;
  }

  @override
  Stream<Map<String, List<BookPhoto>>> watchAllPhotos() =>
      _photosController.stream;

  @override
  Future<BookCopy?> getBook(String id) async => books[id];

  @override
  Future<List<BookCopy>> getBooks() async => books.values.toList();

  @override
  Future<List<BookPhoto>> getPhotos(String bookId) async =>
      photos.values.where((photo) => photo.bookId == bookId).toList();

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
  Stream<List<BookCopy>> watchBooks() => _booksController.stream;
}
