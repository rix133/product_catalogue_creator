import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/catalogue_controller.dart';
import '../models/book_copy.dart';
import '../models/book_photo.dart';
import '../models/collectible_risk.dart';
import '../widgets/abebooks_button.dart';
import '../widgets/book_photo_picker.dart';
import '../widgets/risk_banner.dart';

class BookEditorScreen extends StatefulWidget {
  const BookEditorScreen({
    super.key,
    required this.book,
    required this.controller,
  });

  final BookCopy book;
  final CatalogueController controller;

  @override
  State<BookEditorScreen> createState() => _BookEditorScreenState();
}

class _BookEditorScreenState extends State<BookEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _photoSectionKey = GlobalKey();
  final _photoRoleController = ValueNotifier<BookPhotoRole>(
    BookPhotoRole.front,
  );

  late final TextEditingController _title;
  late final TextEditingController _subtitle;
  late final TextEditingController _authors;
  late final TextEditingController _publisher;
  late final TextEditingController _publicationDate;
  late final TextEditingController _language;
  late final TextEditingController _format;
  late final TextEditingController _location;
  late final TextEditingController _quantity;
  late final TextEditingController _notes;
  late final TextEditingController _price;

  late BookCondition _condition;
  late String _currency;
  late ListingStatus _listingStatus;
  late bool _physicalInspectionComplete;
  late BookCopy _sourceBook;

  List<BookPhoto> _photos = const [];
  bool _loadingPhotos = true;
  bool _saving = false;
  bool _lookingUp = false;
  bool _hasUnsavedChanges = false;
  bool _allowPop = false;
  bool _suppressDirtyTracking = false;

  @override
  void initState() {
    super.initState();
    _sourceBook = widget.book;
    _title = TextEditingController(text: widget.book.title);
    _subtitle = TextEditingController(text: widget.book.subtitle);
    _authors = TextEditingController(text: widget.book.authorText);
    _publisher = TextEditingController(text: widget.book.publisher);
    _publicationDate = TextEditingController(text: widget.book.publicationDate);
    _language = TextEditingController(text: widget.book.language);
    _format = TextEditingController(text: widget.book.format);
    _location = TextEditingController(text: widget.book.location);
    _quantity = TextEditingController(text: widget.book.quantity.toString());
    _notes = TextEditingController(text: widget.book.notes);
    _price = TextEditingController(
      text: widget.book.priceMinor == null
          ? ''
          : (widget.book.priceMinor! / 100).toStringAsFixed(2),
    );
    _condition = widget.book.condition;
    _currency =
        CatalogueController.supportedCurrencies.contains(widget.book.currency)
        ? widget.book.currency
        : 'EUR';
    _listingStatus = widget.book.listingStatus;
    _physicalInspectionComplete = widget.book.physicalInspectionComplete;

    for (final controller in _textControllers) {
      controller.addListener(_markDirty);
    }
    widget.controller.addListener(_onControllerUpdated);
    _loadPhotos();
  }

  List<TextEditingController> get _textControllers => [
    _title,
    _subtitle,
    _authors,
    _publisher,
    _publicationDate,
    _language,
    _format,
    _location,
    _quantity,
    _notes,
    _price,
  ];

  void _markDirty() {
    if (_suppressDirtyTracking) return;
    if (!_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
    } else {
      // Keep live readiness checklist synchronized as the user types.
      setState(() {});
    }
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    final latest = widget.controller.bookById(widget.book.id);
    if (latest == null) return;
    if (latest.revision <= _sourceBook.revision) return;

    // Background metadata or risk enrichment arrived after opening the editor:
    // keep the latest revision/risk/provenance and fill ONLY empty fields so
    // the user's edits are never overwritten.
    _suppressDirtyTracking = true;
    try {
      _sourceBook = latest;
      _writeIfEmpty(_title, latest.title);
      _writeIfEmpty(_subtitle, latest.subtitle);
      _writeIfEmpty(_authors, latest.authorText);
      _writeIfEmpty(_publisher, latest.publisher);
      _writeIfEmpty(_publicationDate, latest.publicationDate);
      _writeIfEmpty(_language, latest.language);
      _writeIfEmpty(_format, latest.format);
    } finally {
      _suppressDirtyTracking = false;
    }
    setState(() {});
  }

  Future<void> _loadPhotos() async {
    final photos = await widget.controller.getPhotos(widget.book.id);
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _loadingPhotos = false;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    _photoRoleController.dispose();
    for (final controller in _textControllers) {
      controller.removeListener(_markDirty);
      controller.dispose();
    }
    super.dispose();
  }

  int? _priceMinor() {
    final text = _price.text.trim();
    if (text.isEmpty) return null;
    final amount = double.tryParse(text.replaceAll(',', '.'));
    if (amount == null || !amount.isFinite || amount < 0) return null;
    return (amount * 100).round();
  }

  bool get _hasFrontPhoto =>
      _photos.any((photo) => photo.role == BookPhotoRole.front);

  BookCopy _candidate({ListingStatus? status}) {
    final authors = _authors.text
        .split(RegExp(r'[,;\n]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    return _sourceBook.copyWith(
      title: _title.text.trim(),
      subtitle: _subtitle.text.trim(),
      authors: authors,
      publisher: _publisher.text.trim(),
      publicationDate: _publicationDate.text.trim(),
      language: _language.text.trim(),
      format: _format.text.trim(),
      location: _location.text.trim(),
      quantity: int.tryParse(_quantity.text.trim()) ?? 1,
      notes: _notes.text.trim(),
      condition: _condition,
      priceMinor: _priceMinor(),
      currency: _currency,
      physicalInspectionComplete: _physicalInspectionComplete,
      listingStatus: status ?? _listingStatus,
      updatedAt: DateTime.now().toUtc(),
      revision: _sourceBook.revision,
    );
  }

  Future<bool> _save({bool closeAfter = true}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return false;
    final candidate = _candidate();
    if (_listingStatus == ListingStatus.ready) {
      final missing = candidate.missingReadinessItems(
        hasFrontPhoto: _hasFrontPhoto,
      );
      if (missing.isNotEmpty) {
        _showMessage(
          'Before marking ready for WooCommerce, complete: ${missing.join(', ')}.',
        );
        return false;
      }
    }

    setState(() => _saving = true);
    await widget.controller.saveBook(candidate);
    await widget.controller.setDefaultCurrency(_currency);
    final persisted = await widget.controller.repository.getBook(
      widget.book.id,
    );
    if (!mounted) return false;
    if (persisted != null) _sourceBook = persisted;
    setState(() {
      _saving = false;
      _hasUnsavedChanges = false;
    });
    if (closeAfter) {
      _allowPop = true;
      Navigator.of(context).pop(true);
    }
    return true;
  }

  Future<void> _refreshMetadata() async {
    if (_lookingUp || _saving) return;
    setState(() => _lookingUp = true);
    try {
      // Save current edits (preserving current draft/ready status) so lookup
      // never overwrites anything the user already typed.
      await widget.controller.saveBook(_candidate());
      final outcome = await widget.controller.refreshMetadata(widget.book.id);
      final refreshed = await widget.controller.repository.getBook(
        widget.book.id,
      );
      if (!mounted) return;
      if (refreshed != null) {
        _suppressDirtyTracking = true;
        try {
          _sourceBook = refreshed;
          _writeIfEmpty(_title, refreshed.title);
          _writeIfEmpty(_subtitle, refreshed.subtitle);
          _writeIfEmpty(_authors, refreshed.authorText);
          _writeIfEmpty(_publisher, refreshed.publisher);
          _writeIfEmpty(_publicationDate, refreshed.publicationDate);
          _writeIfEmpty(_language, refreshed.language);
          _writeIfEmpty(_format, refreshed.format);
        } finally {
          _suppressDirtyTracking = false;
        }
      }
      setState(() => _hasUnsavedChanges = false);
      _showMessage(outcome.message);
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  static void _writeIfEmpty(TextEditingController controller, String value) {
    if (controller.text.trim().isEmpty && value.trim().isNotEmpty) {
      controller.text = value;
    }
  }

  Future<void> _openInspectionGuide(
    CollectibleRiskAssessment assessment,
  ) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(assessment.level.displayLabel),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(assessment.guidance),
              if (assessment.reasons.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final reason in assessment.reasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $reason'),
                  ),
              ],
              const SizedBox(height: 14),
              const Text(
                'What to check on the physical book:',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text('• Copyright / edition page and full number line'),
              const Text('• Publisher name and publication year'),
              const Text('• Dust jacket presence and cover condition'),
              const Text('• Any signature, numbering, or original shrink-wrap'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'photo'),
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Photograph edition page'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'complete'),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Mark inspection done'),
          ),
        ],
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'complete') {
      setState(() {
        _physicalInspectionComplete = true;
        _hasUnsavedChanges = true;
      });
    } else if (action == 'photo') {
      _photoRoleController.value = BookPhotoRole.editionPage;
      final photoContext = _photoSectionKey.currentContext;
      if (photoContext != null && photoContext.mounted) {
        await Scrollable.ensureVisible(
          photoContext,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    }
  }

  Future<void> _confirmPop() async {
    if (!_hasUnsavedChanges) {
      _allowPop = true;
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save your changes?'),
        content: const Text(
          'You made changes to this book that have not been saved yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'stay'),
            child: const Text('Keep editing'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'discard'),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'save'),
            child: const Text('Save & close'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (choice == 'save') {
      await _save(closeAfter: true);
    } else if (choice == 'discard') {
      _allowPop = true;
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDeleteBook() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this book?'),
        content: Text(
          '“${_candidate().displayTitle}” and all ${_photos.length} photo(s) of this physical copy will be permanently deleted.',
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
            child: const Text('Delete book'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.deleteBook(widget.book.id);
    if (!mounted) return;
    _allowPop = true;
    Navigator.of(context).pop();
  }

  Future<void> _deletePhoto(BookPhoto photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: Text('${photo.role.label} will be removed from this book.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete photo'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.deletePhoto(photo.id);
    await _loadPhotos();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final assessment = CollectibleRiskAssessment(
      level: _sourceBook.riskLevel,
      reasons: _sourceBook.riskReasons,
      watchlistMatches: const [],
      matchedRuleIds: const [],
    );
    final previewCandidate = _candidate();
    final missingItems = previewCandidate.missingReadinessItems(
      hasFrontPhoto: _hasFrontPhoto,
    );
    final isBusy = _saving || _lookingUp;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return PopScope(
      canPop: _allowPop || !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmPop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Prepare book listing'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                onPressed: isBusy ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.controller.isTestMode) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3CD),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF8A6500),
                              width: 2,
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.science_outlined,
                                color: Color(0xFF533F00),
                                size: 28,
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'TEST MODE — Practice book only. Your real library is untouched.',
                                  style: TextStyle(
                                    color: Color(0xFF533F00),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      Text(
                        previewCandidate.displayTitle,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        'ISBN ${_sourceBook.isbn13}  •  SKU ${_sourceBook.sku}',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 16),
                      RiskBanner(
                        assessment: assessment,
                        onInspectPhysicalCopy:
                            assessment.requiresPhysicalInspection &&
                                !_physicalInspectionComplete
                            ? () => _openInspectionGuide(assessment)
                            : null,
                      ),
                      if (assessment.requiresPhysicalInspection) ...[
                        const SizedBox(height: 10),
                        Card(
                          color: _physicalInspectionComplete
                              ? const Color(0xFFE7F5EA)
                              : null,
                          child: CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            value: _physicalInspectionComplete,
                            onChanged: (value) => setState(() {
                              _physicalInspectionComplete = value ?? false;
                              _hasUnsavedChanges = true;
                            }),
                            title: const Text(
                              'Physical edition inspection completed',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: const Text(
                              'I checked the copyright/edition page, printing number line, jacket, and condition. This is never an automatic valuation.',
                            ),
                          ),
                        ),
                      ],
                      _section(
                        context,
                        title: '1. Book details',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _field(_title, 'Title'),
                            const SizedBox(height: 12),
                            _field(_subtitle, 'Subtitle (optional)'),
                            const SizedBox(height: 12),
                            _field(
                              _authors,
                              'Author(s)',
                              helper: 'Separate multiple authors with commas.',
                            ),
                            const SizedBox(height: 12),
                            _field(_publisher, 'Publisher'),
                            const SizedBox(height: 12),
                            _field(
                              _publicationDate,
                              'Publication date or year',
                            ),
                            const SizedBox(height: 12),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final stackFields =
                                    constraints.maxWidth < 520 ||
                                    textScale > 1.25;
                                final languageField = _field(
                                  _language,
                                  'Language',
                                );
                                final formatField = _field(
                                  _format,
                                  'Format / binding',
                                );
                                if (stackFields) {
                                  return Column(
                                    children: [
                                      languageField,
                                      const SizedBox(height: 12),
                                      formatField,
                                    ],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: languageField),
                                    const SizedBox(width: 12),
                                    Expanded(child: formatField),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                FilledButton.icon(
                                  onPressed: isBusy ? null : _refreshMetadata,
                                  icon: _lookingUp
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.auto_fix_high_outlined,
                                        ),
                                  label: Text(
                                    _lookingUp
                                        ? 'Looking up online…'
                                        : 'Fill missing details online',
                                  ),
                                ),
                                AbeBooksButton(isbn: _sourceBook.isbn13),
                              ],
                            ),
                            if (_sourceBook.metadataSources.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                'Details source: ${_sourceBook.metadataSources.values.toSet().join(', ')}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                            if (_sourceBook.referenceCoverUrl != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                'An online reference cover exists, but it is never exported as a photo of your physical book.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                      _section(
                        context,
                        title: '2. Your physical copy',
                        child: Column(
                          children: [
                            DropdownButtonFormField<BookCondition>(
                              initialValue: _condition,
                              decoration: const InputDecoration(
                                labelText: 'Condition',
                              ),
                              items: [
                                for (final value in BookCondition.values)
                                  DropdownMenuItem(
                                    value: value,
                                    child: Text(value.label),
                                  ),
                              ],
                              onChanged: (value) => setState(() {
                                _condition = value ?? BookCondition.notSet;
                                _hasUnsavedChanges = true;
                              }),
                            ),
                            const SizedBox(height: 12),
                            _field(
                              _location,
                              'Shelf or storage location',
                              helper: 'For example: Shelf A3 or Box 4',
                            ),
                            const SizedBox(height: 12),
                            _field(
                              _quantity,
                              'Quantity',
                              keyboardType: TextInputType.number,
                              validator: (value) {
                                final count = int.tryParse(value?.trim() ?? '');
                                return count == null || count < 1
                                    ? 'Enter a quantity of at least 1.'
                                    : null;
                              },
                            ),
                            const SizedBox(height: 12),
                            _field(
                              _notes,
                              'Condition & edition notes',
                              helper:
                                  'Mention dust jacket, inscriptions, spine wear, or sealed shrink-wrap.',
                              maxLines: 4,
                            ),
                          ],
                        ),
                      ),
                      KeyedSubtree(
                        key: _photoSectionKey,
                        child: _section(
                          context,
                          title: '3. Photos of this copy',
                          child: _photoSection(context),
                        ),
                      ),
                      _section(
                        context,
                        title: '4. Price & export readiness',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final stackFields =
                                    constraints.maxWidth < 460 ||
                                    textScale > 1.25;
                                final priceField = _field(
                                  _price,
                                  'Your selling price',
                                  helper: 'For example: 14.50',
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  validator: (value) {
                                    if ((value ?? '').trim().isEmpty) {
                                      return null;
                                    }
                                    return _priceMinor() == null
                                        ? 'Enter a non-negative price, such as 12.50.'
                                        : null;
                                  },
                                );
                                final currencyField =
                                    DropdownButtonFormField<String>(
                                      initialValue: _currency,
                                      decoration: const InputDecoration(
                                        labelText: 'Currency',
                                      ),
                                      items: [
                                        for (final code
                                            in CatalogueController
                                                .supportedCurrencies)
                                          DropdownMenuItem(
                                            value: code,
                                            child: Text(code),
                                          ),
                                      ],
                                      onChanged: (value) => setState(() {
                                        _currency = value ?? 'EUR';
                                        _hasUnsavedChanges = true;
                                      }),
                                    );
                                if (stackFields) {
                                  return Column(
                                    children: [
                                      priceField,
                                      const SizedBox(height: 12),
                                      currencyField,
                                    ],
                                  );
                                }
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 2, child: priceField),
                                    const SizedBox(width: 12),
                                    Expanded(child: currencyField),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                            _ReadinessChecklist(
                              hasTitle: _title.text.trim().isNotEmpty,
                              hasCondition: _condition != BookCondition.notSet,
                              hasPrice: _priceMinor() != null,
                              hasFrontPhoto: _hasFrontPhoto,
                              requiresInspection:
                                  assessment.requiresPhysicalInspection,
                              inspectionComplete: _physicalInspectionComplete,
                            ),
                            const SizedBox(height: 12),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: _listingStatus == ListingStatus.ready,
                              onChanged: (ready) {
                                if (ready && missingItems.isNotEmpty) {
                                  _showMessage(
                                    'Still needed before marking ready: ${missingItems.join(', ')}.',
                                  );
                                  return;
                                }
                                setState(() {
                                  _listingStatus = ready
                                      ? ListingStatus.ready
                                      : ListingStatus.draft;
                                  _hasUnsavedChanges = true;
                                });
                              },
                              title: const Text(
                                'Ready for WooCommerce export',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: const Text(
                                'Ready books are exported as unpublished drafts. You always set the price.',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: isBusy ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_saving ? 'Saving…' : 'Save book'),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.error,
                            width: 1.5,
                          ),
                        ),
                        onPressed: isBusy ? null : _confirmDeleteBook,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Delete this book'),
                      ),
                      const SizedBox(height: 36),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoSection(BuildContext context) {
    if (_loadingPhotos) return const Center(child: CircularProgressIndicator());
    return BookPhotoPicker(
      bookId: _sourceBook.id,
      sku: _sourceBook.sku,
      photos: _photos,
      showHeader: false,
      cameraEnabled: !kIsWeb,
      roleController: _photoRoleController,
      onPhotoAdded: (photo) async {
        await widget.controller.savePhoto(photo);
        await _loadPhotos();
      },
      onPhotoRemoved: _deletePhoto,
    );
  }

  static Widget _section(
    BuildContext context, {
    required String title,
    required Widget child,
  }) => Card(
    margin: const EdgeInsets.only(top: 18),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );

  static Widget _field(
    TextEditingController controller,
    String label, {
    String? helper,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: controller,
    maxLines: maxLines,
    keyboardType: keyboardType,
    decoration: InputDecoration(labelText: label, helperText: helper),
    validator: validator,
  );
}

class _ReadinessChecklist extends StatelessWidget {
  const _ReadinessChecklist({
    required this.hasTitle,
    required this.hasCondition,
    required this.hasPrice,
    required this.hasFrontPhoto,
    required this.requiresInspection,
    required this.inspectionComplete,
  });

  final bool hasTitle;
  final bool hasCondition;
  final bool hasPrice;
  final bool hasFrontPhoto;
  final bool requiresInspection;
  final bool inspectionComplete;

  @override
  Widget build(BuildContext context) {
    final items = <(String, bool)>[
      ('Title entered', hasTitle),
      ('Condition selected', hasCondition),
      ('Selling price set', hasPrice),
      ('Front cover photo added', hasFrontPhoto),
      if (requiresInspection)
        ('Physical edition inspection checked', inspectionComplete),
    ];

    final allReady = items.every((item) => item.$2);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: allReady ? const Color(0xFFE7F5EA) : const Color(0xFFFFF8E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: allReady ? const Color(0xFF1D6433) : const Color(0xFF8A6500),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            allReady
                ? 'All export checks complete'
                : 'Checklist for WooCommerce export',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: allReady
                  ? const Color(0xFF174D27)
                  : const Color(0xFF5C4300),
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    item.$2 ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 22,
                    color: item.$2
                        ? const Color(0xFF174D27)
                        : const Color(0xFF7A5900),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.$1,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: item.$2 ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
