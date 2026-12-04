import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/catalogue_controller.dart';
import '../models/book_copy.dart';
import '../models/book_photo.dart';
import '../models/catalogue_workspace.dart';
import '../models/collectible_risk.dart';
import '../services/bundle_file_service.dart';
import '../services/catalogue_bundle_service.dart';
import '../services/readable_catalogue_csv_service.dart';
import '../services/woocommerce_bundle_service.dart';
import '../widgets/abebooks_button.dart';
import '../widgets/scan_button.dart';
import 'book_editor_screen.dart';

enum _BookFilter { all, needsCheck, drafts, ready }

typedef WorkspaceControllerFactory =
    CatalogueController Function(CatalogueWorkspace workspace);

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.controller,
    this.controllerFactory,
    this.initialWorkspace = CatalogueWorkspace.real,
  });

  final CatalogueController? controller;
  final WorkspaceControllerFactory? controllerFactory;
  final CatalogueWorkspace initialWorkspace;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late CatalogueController _controller;
  late bool _ownsController;
  late CatalogueWorkspace _workspace;
  final _location = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _search = TextEditingController();
  final _fileService = const BundleFileService();
  final _catalogueBundles = const CatalogueBundleService();
  final _readableCsv = const ReadableCatalogueCsvService();
  final _wooBundles = const WooCommerceBundleService();

  int _selectedTab = 0;
  _BookFilter _filter = _BookFilter.all;
  bool _showScanDefaults = false;
  bool _transferBusy = false;

  bool get _canSwitchWorkspace =>
      widget.controller == null || widget.controllerFactory != null;

  @override
  void initState() {
    super.initState();
    _workspace = widget.controller?.workspace ?? widget.initialWorkspace;
    if (widget.controller != null) {
      _ownsController = false;
      _controller = widget.controller!;
    } else {
      _ownsController = true;
      _controller = _buildController(_workspace);
    }
    unawaited(_controller.initialize());
  }

  CatalogueController _buildController(CatalogueWorkspace workspace) =>
      widget.controllerFactory?.call(workspace) ??
      CatalogueController.local(workspace: workspace);

  Future<void> _switchWorkspace(CatalogueWorkspace next) async {
    if (next == _workspace || !_canSwitchWorkspace) return;
    final previous = _controller;
    final shouldDisposePrevious = _ownsController;

    final replacement = _buildController(next);
    setState(() {
      _workspace = next;
      _controller = replacement;
      _ownsController = true;
      _filter = _BookFilter.all;
      _search.clear();
    });
    if (shouldDisposePrevious) previous.dispose();
    await replacement.initialize();
    if (!mounted) return;
    _showMessage(
      next.isTest
          ? 'Switched to Test mode. Scan freely — your real library is safe and untouched.'
          : 'Switched back to your Real library.',
    );
  }

  Future<void> _showWorkspaceDialog() async {
    final chosen = await showDialog<CatalogueWorkspace>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Choose library database'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Your Real library and Test mode are stored in two completely separate local databases on this device.',
              ),
              const SizedBox(height: 16),
              _WorkspaceOptionCard(
                title: 'Real library',
                subtitle: 'Your actual books, photos, and WooCommerce drafts.',
                icon: Icons.menu_book,
                selected: !_workspace.isTest,
                onTap: () =>
                    Navigator.pop(dialogContext, CatalogueWorkspace.real),
              ),
              const SizedBox(height: 12),
              _WorkspaceOptionCard(
                title: 'Test mode (safe practice)',
                subtitle:
                    'Scan random books, load sample warnings, and reset anytime without touching your real library.',
                icon: Icons.science_outlined,
                selected: _workspace.isTest,
                accentColor: const Color(0xFFFFF3CD),
                onTap: () =>
                    Navigator.pop(dialogContext, CatalogueWorkspace.test),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (chosen != null && chosen != _workspace) {
      await _switchWorkspace(chosen);
    }
  }

  Future<void> _loadSampleTestBooks() async {
    if (!_controller.isTestMode) return;
    final added = await _controller.loadSampleTestBooks();
    if (mounted) {
      _showMessage(
        'Added $added sample books to Test mode. Try tapping the red warning book!',
      );
    }
  }

  Future<void> _confirmResetTestCatalogue() async {
    if (!_controller.isTestMode) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear all test books?'),
        content: Text(
          'This removes all ${_controller.books.length} practice book(s) and photos from Test mode. Your Real library will NOT be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear test books'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _controller.resetTestCatalogue();
    }
  }

  @override
  void dispose() {
    _location.dispose();
    _quantity.dispose();
    _notes.dispose();
    _search.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _addBook(String isbn) async {
    final count = int.tryParse(_quantity.text.trim()) ?? 1;
    final book = await _controller.addBook(
      barcode: isbn,
      location: _location.text,
      quantity: count,
      notes: _notes.text,
    );
    if (!mounted || book == null) return;
    _quantity.text = '1';
    _notes.clear();

    if (book.riskLevel == CollectibleRiskLevel.high ||
        book.riskLevel == CollectibleRiskLevel.review) {
      unawaited(HapticFeedback.heavyImpact());
      await _showFlaggedScanDialog(book);
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            _controller.isTestMode
                ? 'Saved ISBN ${book.isbn13} to Test mode. Looking up details…'
                : 'Saved ISBN ${book.isbn13}. Looking up details…',
          ),
          action: SnackBarAction(
            label: 'Edit',
            onPressed: () {
              final latest = _controller.bookById(book.id) ?? book;
              unawaited(_openEditor(latest));
            },
          ),
        ),
      );
  }

  Future<void> _showFlaggedScanDialog(BookCopy book) async {
    final isHigh = book.riskLevel == CollectibleRiskLevel.high;
    final openNow = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isHigh
            ? const Color(0xFFFFECEC)
            : const Color(0xFFFFF3E0),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isHigh
                  ? Icons.warning_amber_rounded
                  : Icons.find_in_page_outlined,
              size: 34,
              color: isHigh ? const Color(0xFF781B1B) : const Color(0xFF643100),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                book.riskLevel.displayLabel,
                style: TextStyle(
                  color: isHigh
                      ? const Color(0xFF781B1B)
                      : const Color(0xFF643100),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ISBN ${book.isbn13} was saved to ${_workspace.label}.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                isHigh
                    ? 'A valuable physical printing or variant may share this ISBN. Do not rely on a generic ISBN price before checking the copyright/edition page.'
                    : 'This edition deserves a quick physical check before setting your price.',
              ),
              if (book.riskReasons.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final reason in book.riskReasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $reason'),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep scanning'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.menu_book_rounded),
            label: const Text('Inspect & edit now'),
          ),
        ],
      ),
    );
    if (openNow == true && mounted) {
      final latest = _controller.bookById(book.id) ?? book;
      await _openEditor(latest);
    }
  }

  Future<void> _openEditor(BookCopy book) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => BookEditorScreen(book: book, controller: _controller),
    ),
  );

  Future<void> _confirmDelete(BookCopy book) async {
    final photoCount = _controller.photosFor(book.id).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this book?'),
        content: Text(
          '“${book.displayTitle}” and $photoCount photo(s) of this physical copy will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete book'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _controller.deleteBook(book.id);
  }

  Future<void> _showHelpAndStorage() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('How Book Catalogue 2 works'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: const SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Try Test mode safely first',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Tap the library button at the top to switch into Test mode. You can scan random books or load sample books without affecting your Real library.',
                ),
                SizedBox(height: 12),
                Text(
                  '1. Scan or type a book ISBN',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Each physical copy is saved immediately on this device, even without internet.',
                ),
                SizedBox(height: 12),
                Text(
                  '2. Check any red or amber warning',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Some ISBNs are shared by ordinary printings and rare first editions. Always check the copyright/edition page when warned.',
                ),
                SizedBox(height: 12),
                Text(
                  '3. Send a list to your computer anytime',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Open the “Export” tab to send yourself a simple CSV spreadsheet (opens straight in Excel or LibreOffice), a full Catalogue ZIP with photos, or WooCommerce drafts.',
                ),
                SizedBox(height: 16),
                Divider(),
                SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.phonelink_lock_outlined, size: 28),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Local-only storage is active. This app installs separately from your older scanner and never overwrites it.',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportReadableCsv() async {
    setState(() => _transferBusy = true);
    try {
      final photosByBook = await _controller.getAllPhotos();
      final now = DateTime.now();
      final bytes = _readableCsv.exportCsv(
        copies: _controller.books,
        photosByBook: photosByBook,
      );
      final saved = await _fileService.saveCsv(
        bytes: bytes,
        suggestedName:
            'book-list-${_workspace.fileTag}-${_fileTimestamp(now)}.csv',
        sharePositionOrigin: _shareOrigin(),
      );
      if (saved && mounted) {
        _showMessage(
          'CSV spreadsheet prepared with ${_controller.books.length} book(s) for computer viewing.',
        );
      }
    } on Exception catch (error) {
      if (mounted) _showMessage('CSV export failed: $error');
    } finally {
      if (mounted) setState(() => _transferBusy = false);
    }
  }

  Future<void> _exportCatalogue() async {
    setState(() => _transferBusy = true);
    try {
      final photosByBook = await _controller.getAllPhotos();
      final photos = photosByBook.values.expand((items) => items).toList();
      final now = DateTime.now();
      final bytes = _catalogueBundles.exportBundle(
        copies: _controller.books,
        photos: photos,
        createdAt: now,
      );
      final saved = await _fileService.saveZip(
        bytes: bytes,
        suggestedName:
            'book-catalogue-${_workspace.fileTag}-${_fileTimestamp(now)}.zip',
        sharePositionOrigin: _shareOrigin(),
      );
      if (saved && mounted) {
        _showMessage(
          'Catalogue ZIP ready with ${_controller.books.length} copies and ${photos.length} photos.',
        );
      }
    } on Exception catch (error) {
      if (mounted) _showMessage('Catalogue export failed: $error');
    } finally {
      if (mounted) setState(() => _transferBusy = false);
    }
  }

  Future<void> _importCatalogue() async {
    setState(() => _transferBusy = true);
    try {
      final bytes = await _fileService.chooseZip();
      if (bytes == null) return;
      final incoming = _catalogueBundles.importBundle(bytes);
      final localById = {for (final book in _controller.books) book.id: book};
      final newCount = incoming.copiesById.keys
          .where((id) => !localById.containsKey(id))
          .length;
      final newerCount = incoming.copiesById.values
          .where(
            (book) =>
                localById[book.id] != null &&
                book.revision > localById[book.id]!.revision,
          )
          .length;
      final photoCount = incoming.photosByCopyId.values.fold<int>(
        0,
        (total, photos) => total + photos.length,
      );

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Import into ${_workspace.label}?'),
          content: Text(
            'Checked ${incoming.copiesById.length} physical copies and $photoCount photos. '
            '$newCount copies are new and $newerCount have newer edits. '
            'Copies are matched only by their internal copy ID, never by ISBN.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Import and merge'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await _controller.mergeCatalogue(
        incoming.copiesById.values.toList(growable: false),
        incoming.photosByCopyId,
      );
      if (mounted) {
        _showMessage(
          'Import complete into ${_workspace.label}. Added $newCount copies and updated $newerCount copies.',
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        _showMessage(
          'Nothing was imported. Your catalogue was left unchanged: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _transferBusy = false);
    }
  }

  Future<void> _exportWooCommerce() async {
    final currency = await _chooseStoreCurrency();
    if (currency == null || !mounted) return;
    await _controller.setDefaultCurrency(currency);
    if (!mounted) return;
    setState(() => _transferBusy = true);
    try {
      final photosByBook = await _controller.getAllPhotos();
      final photos = photosByBook.values.expand((items) => items).toList();
      final now = DateTime.now();
      final bundle = _wooBundles.exportBundle(
        copies: _controller.books,
        photos: photos,
        createdAt: now,
        storeCurrency: currency,
      );
      if (!mounted) return;
      if (bundle.exportedCount == 0) {
        final reasons = bundle.skipped
            .take(5)
            .map((issue) => '• ${issue.reason}')
            .join('\n');
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('No listings are ready yet'),
            content: Text(
              reasons.isEmpty
                  ? 'Open a book, add its title, condition, selling price, front cover photo, and turn on “Ready for WooCommerce export”.'
                  : 'Complete at least one book before exporting:\n\n$reasons',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  setState(() {
                    _selectedTab = 0;
                    _filter = _BookFilter.drafts;
                  });
                },
                child: const Text('Show draft books'),
              ),
            ],
          ),
        );
        return;
      }

      final saved = await _fileService.saveZip(
        bytes: bundle.bytes,
        suggestedName:
            'woocommerce-books-${_workspace.fileTag}-${_fileTimestamp(now)}.zip',
        sharePositionOrigin: _shareOrigin(),
      );
      if (saved && mounted) {
        _showMessage(
          'WooCommerce ZIP ready with ${bundle.exportedCount} draft products and ${bundle.imageFileNames.length} photos. ${bundle.skipped.length} incomplete records were skipped.',
        );
      }
    } on Exception catch (error) {
      if (mounted) _showMessage('WooCommerce export failed: $error');
    } finally {
      if (mounted) setState(() => _transferBusy = false);
    }
  }

  Future<String?> _chooseStoreCurrency() => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('WooCommerce store currency'),
      children: [
        for (final currency in CatalogueController.supportedCurrencies)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, currency),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Row(
              children: [
                Icon(
                  currency == _controller.defaultCurrency
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                const SizedBox(width: 12),
                Text(
                  currency,
                  style: Theme.of(dialogContext).textTheme.titleMedium,
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Rect? _shareOrigin() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  static String _fileTimestamp(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}${two(local.month)}${two(local.day)}-'
        '${two(local.hour)}${two(local.minute)}';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<BookCopy> _filteredBooks() {
    final query = _search.text.trim().toLowerCase();
    return _controller.books
        .where((book) {
          final matchesFilter = switch (_filter) {
            _BookFilter.all => true,
            _BookFilter.needsCheck =>
              book.requiresPhysicalInspection &&
                  !book.physicalInspectionComplete,
            _BookFilter.drafts => !_isBookFullyReady(book),
            _BookFilter.ready => _isBookFullyReady(book),
          };
          if (!matchesFilter) return false;
          if (query.isEmpty) return true;
          return book.title.toLowerCase().contains(query) ||
              book.subtitle.toLowerCase().contains(query) ||
              book.authorText.toLowerCase().contains(query) ||
              book.isbn13.toLowerCase().contains(query) ||
              (book.isbn10?.toLowerCase().contains(query) ?? false) ||
              book.sku.toLowerCase().contains(query) ||
              book.location.toLowerCase().contains(query) ||
              book.notes.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  bool _isBookFullyReady(BookCopy book) =>
      book.listingStatus == ListingStatus.ready &&
      book.readinessProblem == null &&
      _controller.hasFrontPhoto(book.id);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(
            _selectedTab == 0 ? 'Book Catalogue 2' : 'Export & Backup',
          ),
          actions: [
            if (_canSwitchWorkspace)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 46),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    backgroundColor: _workspace.isTest
                        ? const Color(0xFFFFF3CD)
                        : null,
                    foregroundColor: _workspace.isTest
                        ? const Color(0xFF533F00)
                        : null,
                    side: BorderSide(
                      color: _workspace.isTest
                          ? const Color(0xFF8A6500)
                          : Theme.of(context).colorScheme.outline,
                      width: _workspace.isTest ? 2 : 1.2,
                    ),
                  ),
                  onPressed: _showWorkspaceDialog,
                  icon: Icon(
                    _workspace.isTest
                        ? Icons.science_outlined
                        : Icons.swap_horiz,
                    size: 22,
                  ),
                  label: Text(_workspace.shortLabel),
                ),
              ),
            TextButton.icon(
              onPressed: _showHelpAndStorage,
              icon: const Icon(Icons.help_outline),
              label: const Text('Help'),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: _controller.isLoading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Opening your local catalogue…'),
                    ],
                  ),
                )
              : _selectedTab == 0
              ? _booksTab(context)
              : _exportTab(context),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTab,
          onDestinationSelected: (index) =>
              setState(() => _selectedTab = index),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.menu_book_outlined),
              selectedIcon: const Icon(Icons.menu_book),
              label: _controller.books.isEmpty
                  ? 'Books'
                  : 'Books (${_controller.books.length})',
            ),
            const NavigationDestination(
              icon: Icon(Icons.import_export_outlined),
              selectedIcon: Icon(Icons.import_export),
              label: 'Export',
            ),
          ],
        ),
      ),
    );
  }

  Widget _testModeBanner(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF3CD),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFF8A6500), width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.science_outlined, size: 30, color: Color(0xFF533F00)),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TEST MODE — Safe practice database',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF533F00),
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Scan random books or try sample books here. Your Real library is completely separate and untouched.',
                    style: TextStyle(fontSize: 16, color: Color(0xFF533F00)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF533F00),
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 50),
              ),
              onPressed: _loadSampleTestBooks,
              icon: const Icon(Icons.library_add_outlined),
              label: const Text('Load 3 sample books'),
            ),
            if (_controller.books.isNotEmpty)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF533F00),
                  side: const BorderSide(color: Color(0xFF533F00), width: 1.5),
                  minimumSize: const Size(48, 50),
                ),
                onPressed: _confirmResetTestCatalogue,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear test books'),
              ),
            if (_canSwitchWorkspace)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF533F00),
                  side: const BorderSide(color: Color(0xFF533F00), width: 1.5),
                  minimumSize: const Size(48, 50),
                ),
                onPressed: () => _switchWorkspace(CatalogueWorkspace.real),
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('Switch to Real library'),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _booksTab(BuildContext context) {
    final visibleBooks = _filteredBooks();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_controller.isTestMode) _testModeBanner(context),
                if (_controller.error case final error?)
                  _messageCard(
                    context,
                    error,
                    Icons.error_outline,
                    Theme.of(context).colorScheme.errorContainer,
                  ),
                if (_controller.notice case final notice?)
                  _messageCard(
                    context,
                    notice,
                    Icons.info_outline,
                    Theme.of(context).colorScheme.secondaryContainer,
                  ),
                _scanPanel(context),
                const SizedBox(height: 20),
                if (_controller.books.isNotEmpty) ...[
                  _searchAndFilterPanel(context),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _controller.isTestMode ? 'Test books' : 'Your books',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                    Text(
                      '${visibleBooks.length} of ${_controller.books.length}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_controller.books.isEmpty)
                  _emptyState(context)
                else if (visibleBooks.isEmpty)
                  _noMatchesState(context)
                else
                  for (final book in visibleBooks)
                    _BookCard(
                      book: book,
                      photos: _controller.photosFor(book.id),
                      frontPhoto: _controller.frontPhotoFor(book.id),
                      metadataLoading: _controller.isMetadataLoading(book.id),
                      onEdit: () => _openEditor(book),
                      onDelete: () => _confirmDelete(book),
                    ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _exportTab(BuildContext context) {
    final total = _controller.books.length;
    final ready = _controller.readyBookCount;
    final drafts = _controller.draftBookCount;
    final flagged = _controller.flaggedNeedingInspectionCount;
    final photos = _controller.totalPhotoCount;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_controller.isTestMode) _testModeBanner(context),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_workspace.label} summary',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _SummaryPill(
                              label: 'Books',
                              value: '$total',
                              icon: Icons.menu_book_outlined,
                            ),
                            _SummaryPill(
                              label: 'Photos',
                              value: '$photos',
                              icon: Icons.photo_camera_outlined,
                            ),
                            _SummaryPill(
                              label: 'Ready',
                              value: '$ready',
                              icon: Icons.check_circle_outline,
                              highlight: ready > 0
                                  ? const Color(0xFFE7F5EA)
                                  : null,
                            ),
                            _SummaryPill(
                              label: 'Drafts',
                              value: '$drafts',
                              icon: Icons.edit_note_outlined,
                            ),
                            if (flagged > 0)
                              _SummaryPill(
                                label: 'Need check',
                                value: '$flagged',
                                icon: Icons.warning_amber_rounded,
                                highlight: const Color(0xFFFFE3E3),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '1. Send simple list to your computer (CSV)',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Creates one easy spreadsheet file with ALL scanned books (including drafts, warnings, shelves, prices, and notes). Email or share it to yourself and open it straight in Excel or LibreOffice on your computer.',
                        ),
                        const SizedBox(height: 16),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton.icon(
                            onPressed: _transferBusy || total == 0
                                ? null
                                : _exportReadableCsv,
                            icon: const Icon(Icons.table_view_outlined),
                            label: const Text('Send CSV list to computer'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '2. Full backup with photos (Catalogue ZIP)',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Saves every book record AND all physical-copy photos into one ZIP archive so you can back up your work or open it in the web app.',
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _transferBusy || total == 0
                                  ? null
                                  : _exportCatalogue,
                              icon: const Icon(Icons.archive_outlined),
                              label: const Text('Export catalogue ZIP'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _transferBusy
                                  ? null
                                  : _importCatalogue,
                              icon: const Icon(Icons.file_open_outlined),
                              label: const Text('Import catalogue ZIP'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '3. Export for WooCommerce store',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          ready == 0
                              ? 'None of your $total book(s) are marked ready yet. Open a book to add its title, condition, price, front-cover photo, and turn on “Ready for WooCommerce export”.'
                              : '$ready of $total book(s) are ready. Creates a ZIP with photos, a WooCommerce CSV (all set as unpublished drafts), and step-by-step upload instructions.',
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            FilledButton.icon(
                              onPressed: total == 0 || _transferBusy
                                  ? null
                                  : _exportWooCommerce,
                              icon: const Icon(Icons.storefront_outlined),
                              label: const Text('Export WooCommerce ZIP'),
                            ),
                            if (drafts > 0)
                              OutlinedButton.icon(
                                onPressed: () => setState(() {
                                  _selectedTab = 0;
                                  _filter = _BookFilter.drafts;
                                }),
                                icon: const Icon(Icons.edit_note_outlined),
                                label: Text('Review $drafts draft(s)'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_canSwitchWorkspace) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '4. Real library vs Test mode',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _workspace.isTest
                                ? 'You are currently in Test mode (practice database). Switch back when you are ready to scan your real library.'
                                : 'You are currently in your Real library. Want to test scanning random books without saving them here? Switch to Test mode.',
                          ),
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _showWorkspaceDialog,
                              icon: const Icon(Icons.swap_horiz),
                              label: Text(
                                _workspace.isTest
                                    ? 'Switch to Real library'
                                    : 'Switch to Test mode',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _messageCard(
    BuildContext context,
    String message,
    IconData icon,
    Color background,
  ) => Card(
    color: background,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(icon, size: 30),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
          TextButton(
            onPressed: _controller.clearMessages,
            child: const Text('Dismiss'),
          ),
        ],
      ),
    ),
  );

  Widget _scanPanel(BuildContext context) {
    final activeDefaults = <String>[
      if (_location.text.trim().isNotEmpty) 'Shelf: ${_location.text.trim()}',
      if ((int.tryParse(_quantity.text.trim()) ?? 1) > 1)
        'Qty: ${_quantity.text.trim()}',
      if (_notes.text.trim().isNotEmpty) 'Note set',
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _controller.isTestMode
                  ? 'Add a test book'
                  : 'Add a physical book',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            ScanButton(
              showAddedSnackBar: false,
              onAddBook: (isbn) => unawaited(_addBook(isbn)),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () =>
                  setState(() => _showScanDefaults = !_showScanDefaults),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Row(
                  children: [
                    Icon(
                      _showScanDefaults
                          ? Icons.expand_less
                          : Icons.tune_outlined,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        activeDefaults.isEmpty
                            ? 'Optional shelf or note for next scan'
                            : 'Next scan: ${activeDefaults.join(' • ')}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showScanDefaults) ...[
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 660;
                  final location = TextField(
                    controller: _location,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Shelf or storage location (optional)',
                      hintText: 'For example: Shelf A3',
                    ),
                  );
                  final quantity = TextField(
                    controller: _quantity,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Quantity'),
                  );
                  if (!wide) {
                    return Column(
                      children: [
                        location,
                        const SizedBox(height: 12),
                        quantity,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 3, child: location),
                      const SizedBox(width: 12),
                      Expanded(child: quantity),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                onChanged: (_) => setState(() {}),
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Quick note for the next copy (optional)',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _searchAndFilterPanel(BuildContext context) {
    final total = _controller.books.length;
    final needsCheck = _controller.flaggedNeedingInspectionCount;
    final ready = _controller.readyBookCount;
    final drafts = _controller.draftBookCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Search your books',
            hintText: 'Title, author, ISBN, or shelf',
            prefixIcon: const Icon(Icons.search, size: 26),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.clear),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilterChip(
              selected: _filter == _BookFilter.all,
              label: Text('All ($total)'),
              onSelected: (_) => setState(() => _filter = _BookFilter.all),
            ),
            if (needsCheck > 0 || _filter == _BookFilter.needsCheck)
              FilterChip(
                selected: _filter == _BookFilter.needsCheck,
                avatar: const Icon(Icons.warning_amber_rounded, size: 20),
                label: Text('Needs check ($needsCheck)'),
                onSelected: (_) =>
                    setState(() => _filter = _BookFilter.needsCheck),
              ),
            FilterChip(
              selected: _filter == _BookFilter.drafts,
              label: Text('Drafts ($drafts)'),
              onSelected: (_) => setState(() => _filter = _BookFilter.drafts),
            ),
            FilterChip(
              selected: _filter == _BookFilter.ready,
              label: Text('Ready ($ready)'),
              onSelected: (_) => setState(() => _filter = _BookFilter.ready),
            ),
          ],
        ),
      ],
    );
  }

  Widget _emptyState(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(
            _controller.isTestMode
                ? Icons.science_outlined
                : Icons.menu_book_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            _controller.isTestMode
                ? 'Test catalogue is empty'
                : 'No books in your Real library yet',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            _controller.isTestMode
                ? 'Scan random books above or tap “Load 3 sample books” to see how warnings, photos, and CSV export work.'
                : 'Tap “Scan ISBN barcode” or “Type ISBN” above. Want to practice first without touching your real library?',
            textAlign: TextAlign.center,
          ),
          if (!_controller.isTestMode && _canSwitchWorkspace) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => _switchWorkspace(CatalogueWorkspace.test),
              icon: const Icon(Icons.science_outlined),
              label: const Text('Try Test mode first'),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _noMatchesState(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(
            'No books match this filter',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              _search.clear();
              setState(() => _filter = _BookFilter.all);
            },
            child: const Text('Show all books'),
          ),
        ],
      ),
    ),
  );
}

class _WorkspaceOptionCard extends StatelessWidget {
  const _WorkspaceOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.accentColor,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? (accentColor ?? colors.primaryContainer)
          : colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 2.5 : 1.2,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (selected) const Icon(Icons.check_circle, size: 24),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle, style: const TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.value,
    required this.icon,
    this.highlight,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? highlight;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: highlight ?? Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 8),
        Text(
          '$value $label',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.photos,
    required this.frontPhoto,
    required this.metadataLoading,
    required this.onEdit,
    required this.onDelete,
  });

  final BookCopy book;
  final List<BookPhoto> photos;
  final BookPhoto? frontPhoto;
  final bool metadataLoading;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final palette = _riskPalette(book.riskLevel, colorScheme);
    final needsAttention =
        book.requiresPhysicalInspection && !book.physicalInspectionComplete;
    final missing = book.missingReadinessItems(
      hasFrontPhoto: frontPhoto != null,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: needsAttention ? palette.$1 : colorScheme.outlineVariant,
          width: needsAttention ? 2.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    avatar: Icon(palette.$2, color: palette.$1, size: 22),
                    label: Text(
                      book.riskLevel.displayLabel,
                      style: TextStyle(
                        color: palette.$1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    backgroundColor: palette.$3,
                    side: BorderSide(color: palette.$1),
                  ),
                  if (book.requiresPhysicalInspection &&
                      book.physicalInspectionComplete)
                    const Chip(
                      avatar: Icon(
                        Icons.verified_outlined,
                        color: Color(0xFF174D27),
                        size: 20,
                      ),
                      label: Text('Inspected'),
                      backgroundColor: Color(0xFFE7F5EA),
                    ),
                  Chip(
                    avatar: Icon(
                      book.listingStatus == ListingStatus.ready
                          ? Icons.check_circle_outline
                          : Icons.edit_note_outlined,
                    ),
                    label: Text(book.listingStatus.label),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (frontPhoto != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        frontPhoto!.bytes,
                        width: 74,
                        height: 102,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          book.displayTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (book.authorText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            book.authorText,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          'ISBN ${book.isbn13}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (metadataLoading) ...[
                const SizedBox(height: 10),
                const Row(
                  children: [
                    SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    SizedBox(width: 10),
                    Expanded(child: Text('Looking up book details online…')),
                  ],
                ),
              ],
              if (needsAttention && book.riskReasons.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: palette.$3,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    book.riskReasons.first,
                    style: TextStyle(
                      color: palette.$1,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  if (book.location.isNotEmpty) Text('Shelf: ${book.location}'),
                  Text(
                    book.priceMinor == null
                        ? 'Price not set'
                        : '${book.currency} ${(book.priceMinor! / 100).toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text('Condition: ${book.condition.label}'),
                  Text(
                    photos.isEmpty
                        ? 'No photos yet'
                        : '${photos.length} ${photos.length == 1 ? 'photo' : 'photos'}',
                  ),
                ],
              ),
              if (book.listingStatus != ListingStatus.ready &&
                  missing.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Still needed to export: ${missing.join(', ')}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Open & edit'),
                  ),
                  AbeBooksButton(isbn: book.isbn13),
                  TextButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static (Color, IconData, Color) _riskPalette(
    CollectibleRiskLevel level,
    ColorScheme colors,
  ) => switch (level) {
    CollectibleRiskLevel.normal => (
      const Color(0xff174d27),
      Icons.check_circle_outline,
      const Color(0xffe7f5ea),
    ),
    CollectibleRiskLevel.check => (
      const Color(0xff533f00),
      Icons.fact_check_outlined,
      const Color(0xfffff3cd),
    ),
    CollectibleRiskLevel.review => (
      const Color(0xff643100),
      Icons.find_in_page_outlined,
      const Color(0xffffe8cc),
    ),
    CollectibleRiskLevel.high => (
      const Color(0xff781b1b),
      Icons.warning_amber_rounded,
      const Color(0xffffe3e3),
    ),
  };
}
