import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../data/app_database.dart';
import '../data/legacy_catalogue_migrator.dart';
import '../models/book_copy.dart';
import '../models/book_photo.dart';
import '../models/catalogue_workspace.dart';
import '../models/isbn_identifier.dart';
import '../services/collectible_risk_assets.dart';
import '../services/collectible_risk_classifier.dart';
import '../services/metadata/book_metadata_lookup_service.dart';
import '../services/metadata/book_metadata_provider.dart';
import '../services/metadata/google_books_metadata_provider.dart';
import '../services/metadata/open_library_metadata_provider.dart';
import '../services/sample_test_books.dart';

enum MetadataRefreshStatus {
  updated,
  partialUpdate,
  alreadyComplete,
  notFound,
  offlineOrFailed,
  inProgress,
}

class MetadataRefreshResult {
  const MetadataRefreshResult(this.status, this.message);

  final MetadataRefreshStatus status;
  final String message;
}

class CatalogueController extends ChangeNotifier {
  CatalogueController({
    required this.repository,
    required BookMetadataLookupService metadataLookup,
    required Future<CollectibleRiskClassifier> Function() riskLoader,
    this.workspace = CatalogueWorkspace.real,
    Future<LegacyMigrationReport> Function()? legacyMigration,
    Uuid uuid = const Uuid(),
    AppDatabase? ownedDatabase,
    http.Client? ownedHttpClient,
  }) : _metadataLookup = metadataLookup,
       _riskLoader = riskLoader,
       _legacyMigration = legacyMigration,
       _uuid = uuid,
       _ownedDatabase = ownedDatabase,
       _ownedHttpClient = ownedHttpClient;

  factory CatalogueController.local({
    CatalogueWorkspace workspace = CatalogueWorkspace.real,
  }) {
    final database = AppDatabase(null, workspace.databaseName);
    final client = http.Client();
    const googleBooksApiKey = String.fromEnvironment('GOOGLE_BOOKS_API_KEY');
    final metadataProviders = <BookMetadataProvider>[
      OpenLibraryMetadataProvider(client: client),
      if (googleBooksApiKey.isNotEmpty)
        GoogleBooksMetadataProvider(client: client, apiKey: googleBooksApiKey),
    ];
    return CatalogueController(
      repository: DriftBookRepository(database),
      metadataLookup: BookMetadataLookupService(metadataProviders),
      riskLoader: CollectibleRiskAssetLoader().loadClassifier,
      workspace: workspace,
      ownedDatabase: database,
      ownedHttpClient: client,
    );
  }

  static const _currencySettingKey = 'default_currency';
  static const supportedCurrencies = ['EUR', 'GBP', 'USD'];

  final BookRepository repository;
  final CatalogueWorkspace workspace;
  final BookMetadataLookupService _metadataLookup;
  final Future<CollectibleRiskClassifier> Function() _riskLoader;
  final Future<LegacyMigrationReport> Function()? _legacyMigration;
  final Uuid _uuid;
  final AppDatabase? _ownedDatabase;
  final http.Client? _ownedHttpClient;

  StreamSubscription<List<BookCopy>>? _bookSubscription;
  StreamSubscription<Map<String, List<BookPhoto>>>? _photoSubscription;
  CollectibleRiskClassifier? _riskClassifier;
  List<BookCopy> _books = const [];
  Map<String, List<BookPhoto>> _photosByBook = const {};
  final Set<String> _metadataLoading = {};
  bool _isLoading = true;
  bool _disposed = false;
  String _defaultCurrency = 'EUR';
  String? _notice;
  String? _error;

  List<BookCopy> get books => _books;
  Map<String, List<BookPhoto>> get photosByBook => _photosByBook;
  bool get isLoading => _isLoading;
  bool get isTestMode => workspace.isTest;
  String get defaultCurrency => _defaultCurrency;
  String? get notice => _notice;
  String? get error => _error;
  bool isMetadataLoading(String bookId) => _metadataLoading.contains(bookId);

  BookCopy? bookById(String id) =>
      _books.where((book) => book.id == id).firstOrNull;

  List<BookPhoto> photosFor(String bookId) =>
      _photosByBook[bookId] ?? const <BookPhoto>[];

  BookPhoto? frontPhotoFor(String bookId) => photosFor(
    bookId,
  ).where((photo) => photo.role == BookPhotoRole.front).firstOrNull;

  bool hasFrontPhoto(String bookId) => frontPhotoFor(bookId) != null;

  int get totalPhotoCount =>
      _photosByBook.values.fold<int>(0, (sum, photos) => sum + photos.length);

  int get readyBookCount => _books
      .where(
        (book) =>
            book.listingStatus == ListingStatus.ready &&
            book.readinessProblem == null &&
            hasFrontPhoto(book.id),
      )
      .length;

  int get draftBookCount => _books.length - readyBookCount;

  int get flaggedNeedingInspectionCount => _books
      .where(
        (book) =>
            book.requiresPhysicalInspection && !book.physicalInspectionComplete,
      )
      .length;

  Future<void> initialize() async {
    _bookSubscription = repository.watchBooks().listen(
      (books) {
        _books = books;
        _isLoading = false;
        _notifySafe();
      },
      onError: (Object error) {
        _error = 'The local catalogue could not be read: $error';
        _isLoading = false;
        _notifySafe();
      },
    );

    _photoSubscription = repository.watchAllPhotos().listen(
      (photos) {
        _photosByBook = photos;
        _notifySafe();
      },
      onError: (_) {
        // Photo summary stream errors should never block the book list.
      },
    );

    try {
      final savedCurrency = await repository.getSetting(_currencySettingKey);
      if (savedCurrency != null &&
          supportedCurrencies.contains(savedCurrency)) {
        _defaultCurrency = savedCurrency;
      }
    } on Exception {
      // Ignore settings read issues and keep EUR default.
    }

    if (!workspace.isTest) {
      try {
        final migration = await (_legacyMigration != null
            ? _legacyMigration()
            : LegacyCatalogueMigrator(repository).runOnce());
        if (migration.imported > 0 || migration.skipped > 0) {
          _notice = 'Imported ${migration.imported} older book records.';
          if (migration.skipped > 0) {
            _notice = '$_notice Skipped ${migration.skipped} invalid rows.';
          }
        }
      } on Exception catch (error) {
        _error =
            'The old books.json file was not changed because migration failed: $error';
      }
    }

    try {
      _riskClassifier = await _riskLoader();
      await _refreshRiskForExistingBooks();
    } on Exception catch (error) {
      _error ??= 'Collectible checks are unavailable: $error';
    }

    _isLoading = false;
    _notifySafe();
  }

  Future<void> setDefaultCurrency(String currency) async {
    final normalized = currency.trim().toUpperCase();
    if (!supportedCurrencies.contains(normalized)) return;
    _defaultCurrency = normalized;
    _notifySafe();
    await repository.setSetting(_currencySettingKey, normalized);
  }

  void clearMessages() {
    _notice = null;
    _error = null;
    _notifySafe();
  }

  Future<BookCopy?> addBook({
    required String barcode,
    String location = '',
    int quantity = 1,
    String notes = '',
  }) async {
    final identifier = IsbnIdentifier.tryParse(barcode);
    if (identifier == null || !identifier.isIsbn) {
      _error = 'No book was added because the ISBN is invalid.';
      _notifySafe();
      return null;
    }

    _error = null;
    final now = DateTime.now().toUtc();
    var book = BookCopy.fromIdentifier(
      id: _uuid.v4(),
      identifier: identifier,
      now: now,
      location: location,
      quantity: quantity,
      notes: notes,
      currency: _defaultCurrency,
    );
    book = _applyRisk(book, now, preserveRevision: true);
    await repository.saveBook(book);
    _notifySafe();

    // Persist the scan before touching the network. Metadata failure can never
    // lose or block a locally captured ISBN.
    unawaited(refreshMetadata(book.id));
    return book;
  }

  Future<MetadataRefreshResult> refreshMetadata(String bookId) async {
    if (!_metadataLoading.add(bookId)) {
      return const MetadataRefreshResult(
        MetadataRefreshStatus.inProgress,
        'Already looking up online details for this book…',
      );
    }
    _notifySafe();
    try {
      final current = await repository.getBook(bookId);
      if (current == null) {
        return const MetadataRefreshResult(
          MetadataRefreshStatus.notFound,
          'This book record could not be found.',
        );
      }
      final result = await _metadataLookup.lookup(current.isbn13);
      final metadata = result.metadata;
      if (metadata == null) {
        if (result.hasProviderFailures) {
          const message =
              'Book saved locally. Online details are unavailable right now — check your internet connection or type them manually.';
          _notice = message;
          return const MetadataRefreshResult(
            MetadataRefreshStatus.offlineOrFailed,
            message,
          );
        }
        final message =
            'No exact online match was found for ${current.isbn13}. You can enter the details manually.';
        _notice = message;
        return MetadataRefreshResult(MetadataRefreshStatus.notFound, message);
      }

      final latest = await repository.getBook(bookId);
      if (latest == null) {
        return const MetadataRefreshResult(
          MetadataRefreshStatus.notFound,
          'This book record was removed before lookup finished.',
        );
      }

      final now = DateTime.now().toUtc();
      final withMetadata = latest.applyMetadata(metadata, now);
      final filledFields = _filledFieldLabels(latest, withMetadata);
      final enriched = _applyRisk(withMetadata, now, preserveRevision: true);
      final changed =
          filledFields.isNotEmpty ||
          enriched.referenceCoverUrl != latest.referenceCoverUrl ||
          enriched.riskLevel != latest.riskLevel ||
          !listEquals(enriched.riskReasons, latest.riskReasons) ||
          enriched.watchlistMatch != latest.watchlistMatch;

      if (changed) {
        await repository.saveBook(enriched);
      }

      if (filledFields.isEmpty) {
        return const MetadataRefreshResult(
          MetadataRefreshStatus.alreadyComplete,
          'No empty fields needed filling. Your existing edits were kept.',
        );
      }

      if (result.hasProviderFailures) {
        final message =
            'Filled ${filledFields.join(', ')} (one online source was unavailable).';
        _notice = message;
        return MetadataRefreshResult(
          MetadataRefreshStatus.partialUpdate,
          message,
        );
      }

      return MetadataRefreshResult(
        MetadataRefreshStatus.updated,
        'Filled ${filledFields.join(', ')} from online book records.',
      );
    } on Exception catch (_) {
      const message =
          'Book saved locally. Online details are unavailable; try again later.';
      _notice = message;
      return const MetadataRefreshResult(
        MetadataRefreshStatus.offlineOrFailed,
        message,
      );
    } finally {
      _metadataLoading.remove(bookId);
      _notifySafe();
    }
  }

  Future<void> saveBook(BookCopy book) async {
    final now = DateTime.now().toUtc();
    final updated = _applyRisk(
      book.copyWith(updatedAt: now),
      now,
      preserveRevision: true,
    );
    await repository.saveBook(updated);
  }

  Future<void> deleteBook(String id) => repository.deleteBook(id);

  Future<void> clearAll() => repository.clearAll();

  /// Loads sample practice books into the isolated Test database only.
  /// Throws [StateError] if called on the real library to prevent accidental
  /// test data pollution.
  Future<int> loadSampleTestBooks() async {
    if (!workspace.isTest) {
      throw StateError('Sample books can only be loaded in Test mode.');
    }
    final now = DateTime.now().toUtc();
    final samples = buildSampleTestBooks(
      now: now,
      currency: _defaultCurrency,
      uuid: _uuid,
    );
    var added = 0;
    for (final sample in samples) {
      final assessed = _applyRisk(sample, now, preserveRevision: true);
      await repository.saveBook(assessed);
      added++;
    }
    _notice =
        'Loaded $added sample books into Test mode. Try opening the red warning book!';
    _notifySafe();
    return added;
  }

  /// Clears every book and photo in the isolated Test database only.
  Future<void> resetTestCatalogue() async {
    if (!workspace.isTest) {
      throw StateError('Only the Test mode catalogue can be reset here.');
    }
    await repository.clearAll();
    _notice = 'Test catalogue cleared. Your real library was not touched.';
    _notifySafe();
  }

  Future<List<BookPhoto>> getPhotos(String bookId) =>
      repository.getPhotos(bookId);

  Future<Map<String, List<BookPhoto>>> getAllPhotos() =>
      repository.getAllPhotos();

  Future<void> savePhoto(BookPhoto photo) => repository.savePhoto(photo);

  Future<void> deletePhoto(String id) => repository.deletePhoto(id);

  Future<void> mergeCatalogue(
    List<BookCopy> books,
    Map<String, List<BookPhoto>> photos,
  ) => repository.mergeCatalogue(books, photos);

  BookCopy _applyRisk(
    BookCopy book,
    DateTime now, {
    bool preserveRevision = false,
  }) {
    final classifier = _riskClassifier;
    if (classifier == null) return book;
    final assessment = classifier.classify(
      identifier: IsbnIdentifier.tryParse(book.isbn13),
      title: '${book.title} ${book.subtitle}',
      author: book.authorText,
      publisher: book.publisher,
      description: book.notes,
    );
    return book.copyWith(
      riskLevel: assessment.level,
      riskReasons: assessment.reasons,
      watchlistMatch: assessment.hasWatchlistMatch,
      updatedAt: now,
      revision: preserveRevision ? book.revision : null,
    );
  }

  static List<String> _filledFieldLabels(BookCopy before, BookCopy after) => [
    if (before.title.trim().isEmpty && after.title.trim().isNotEmpty) 'title',
    if (before.subtitle.trim().isEmpty && after.subtitle.trim().isNotEmpty)
      'subtitle',
    if (before.authors.isEmpty && after.authors.isNotEmpty) 'author',
    if (before.publisher.trim().isEmpty && after.publisher.trim().isNotEmpty)
      'publisher',
    if (before.publicationDate.trim().isEmpty &&
        after.publicationDate.trim().isNotEmpty)
      'publication date',
    if (before.language.trim().isEmpty && after.language.trim().isNotEmpty)
      'language',
    if (before.format.trim().isEmpty && after.format.trim().isNotEmpty)
      'format',
  ];

  Future<void> _refreshRiskForExistingBooks() async {
    final books = await repository.getBooks();
    final now = DateTime.now().toUtc();
    for (final book in books) {
      final assessed = _applyRisk(book, now);
      final changed =
          assessed.riskLevel != book.riskLevel ||
          !listEquals(assessed.riskReasons, book.riskReasons) ||
          assessed.watchlistMatch != book.watchlistMatch;
      if (changed) await repository.saveBook(assessed);
    }
  }

  void _notifySafe() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_bookSubscription?.cancel());
    unawaited(_photoSubscription?.cancel());
    _ownedHttpClient?.close();
    if (_ownedDatabase case final database?) unawaited(database.close());
    super.dispose();
  }
}
