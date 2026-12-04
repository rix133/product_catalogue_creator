import 'book_metadata.dart';
import 'collectible_risk.dart';
import 'isbn_identifier.dart';

enum BookCondition {
  notSet('Not assessed'),
  newBook('New'),
  likeNew('Like new'),
  veryGood('Very good'),
  good('Good'),
  acceptable('Acceptable'),
  poor('Poor');

  const BookCondition(this.label);

  final String label;
}

enum ListingStatus {
  draft('Draft'),
  ready('Ready to export');

  const ListingStatus(this.label);

  final String label;
}

/// The local catalogue record for one physical book copy.
///
/// ISBN is descriptive data, not identity: two copies of the same edition have
/// different [id] and [sku] values because their condition and photos can differ.
class BookCopy {
  BookCopy({
    required this.id,
    required this.sku,
    required this.rawBarcode,
    required this.isbn13,
    required this.createdAt,
    required this.updatedAt,
    this.isbn10,
    this.title = '',
    this.subtitle = '',
    List<String> authors = const [],
    this.publisher = '',
    this.publicationDate = '',
    this.language = '',
    this.format = '',
    this.referenceCoverUrl,
    Map<String, String> metadataSources = const {},
    this.location = '',
    this.quantity = 1,
    this.notes = '',
    this.condition = BookCondition.notSet,
    this.priceMinor,
    this.currency = 'EUR',
    this.riskLevel = CollectibleRiskLevel.normal,
    List<String> riskReasons = const [],
    this.watchlistMatch = false,
    this.physicalInspectionComplete = false,
    this.listingStatus = ListingStatus.draft,
    this.revision = 1,
  }) : authors = List.unmodifiable(authors),
       metadataSources = Map.unmodifiable(metadataSources),
       riskReasons = List.unmodifiable(riskReasons);

  final String id;
  final String sku;
  final String rawBarcode;
  final String? isbn10;
  final String isbn13;
  final String title;
  final String subtitle;
  final List<String> authors;
  final String publisher;
  final String publicationDate;
  final String language;
  final String format;
  final String? referenceCoverUrl;
  final Map<String, String> metadataSources;
  final String location;
  final int quantity;
  final String notes;
  final BookCondition condition;
  final int? priceMinor;
  final String currency;
  final CollectibleRiskLevel riskLevel;
  final List<String> riskReasons;
  final bool watchlistMatch;
  final bool physicalInspectionComplete;
  final ListingStatus listingStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;

  String get displayTitle =>
      title.trim().isEmpty ? 'ISBN $isbn13' : title.trim();

  String get authorText => authors.join(', ');

  bool get requiresPhysicalInspection =>
      riskLevel != CollectibleRiskLevel.normal;

  bool get hasPrice => priceMinor != null && priceMinor! >= 0;

  String? get readinessProblem {
    if (title.trim().isEmpty) return 'Add a title';
    if (condition == BookCondition.notSet) return 'Assess the condition';
    if (!hasPrice) return 'Set a seller price';
    if (requiresPhysicalInspection && !physicalInspectionComplete) {
      return 'Complete the edition inspection';
    }
    return null;
  }

  List<String> missingReadinessItems({required bool hasFrontPhoto}) => [
    if (title.trim().isEmpty) 'Title',
    if (condition == BookCondition.notSet) 'Condition',
    if (!hasPrice) 'Selling price',
    if (!hasFrontPhoto) 'Front cover photo',
    if (requiresPhysicalInspection && !physicalInspectionComplete)
      'Edition inspection',
  ];

  factory BookCopy.fromIdentifier({
    required String id,
    required IsbnIdentifier identifier,
    required DateTime now,
    String location = '',
    int quantity = 1,
    String notes = '',
    String currency = 'EUR',
  }) {
    final compactId = id.replaceAll('-', '').toUpperCase();
    final suffix = compactId.length > 12
        ? compactId.substring(0, 12)
        : compactId;
    return BookCopy(
      id: id,
      sku: 'BOOK-$suffix',
      rawBarcode: identifier.rawValue,
      isbn10: identifier.isbn10,
      isbn13: identifier.isbn13 ?? identifier.ean13,
      location: location.trim(),
      quantity: quantity < 1 ? 1 : quantity,
      notes: notes.trim(),
      currency: currency,
      createdAt: now,
      updatedAt: now,
    );
  }

  BookCopy applyMetadata(BookMetadata metadata, DateTime now) {
    if (metadata.isbn != isbn13 && metadata.isbn != isbn10) return this;

    final nextSources = Map<String, String>.of(metadataSources);
    void record(BookMetadataField field, bool accepted) {
      if (!accepted) return;
      final source = metadata.provenanceFor(field);
      if (source != null) nextSources[field.name] = source.providerLabel;
    }

    final takeTitle =
        title.trim().isEmpty && (metadata.title?.trim().isNotEmpty ?? false);
    final takeSubtitle =
        subtitle.trim().isEmpty &&
        (metadata.subtitle?.trim().isNotEmpty ?? false);
    final takeAuthors = authors.isEmpty && metadata.authors.isNotEmpty;
    final takePublisher =
        publisher.trim().isEmpty &&
        (metadata.publisher?.trim().isNotEmpty ?? false);
    final takePublicationDate =
        publicationDate.trim().isEmpty &&
        (metadata.publicationDate?.trim().isNotEmpty ?? false);
    final takeLanguage =
        language.trim().isEmpty &&
        (metadata.language?.trim().isNotEmpty ?? false);
    final takeFormat =
        format.trim().isEmpty && (metadata.format?.trim().isNotEmpty ?? false);
    final takeCover =
        referenceCoverUrl == null && metadata.referenceCoverUri != null;

    record(BookMetadataField.title, takeTitle);
    record(BookMetadataField.subtitle, takeSubtitle);
    record(BookMetadataField.authors, takeAuthors);
    record(BookMetadataField.publisher, takePublisher);
    record(BookMetadataField.publicationDate, takePublicationDate);
    record(BookMetadataField.language, takeLanguage);
    record(BookMetadataField.format, takeFormat);
    record(BookMetadataField.referenceCover, takeCover);

    return copyWith(
      title: takeTitle ? metadata.title!.trim() : title,
      subtitle: takeSubtitle ? metadata.subtitle!.trim() : subtitle,
      authors: takeAuthors ? metadata.authors : authors,
      publisher: takePublisher ? metadata.publisher!.trim() : publisher,
      publicationDate: takePublicationDate
          ? metadata.publicationDate!.trim()
          : publicationDate,
      language: takeLanguage ? metadata.language!.trim() : language,
      format: takeFormat ? metadata.format!.trim() : format,
      referenceCoverUrl: takeCover
          ? metadata.referenceCoverUri.toString()
          : referenceCoverUrl,
      metadataSources: nextSources,
      updatedAt: now,
    );
  }

  BookCopy withRisk(CollectibleRiskAssessment assessment, DateTime now) =>
      copyWith(
        riskLevel: assessment.level,
        riskReasons: assessment.reasons,
        watchlistMatch: assessment.hasWatchlistMatch,
        updatedAt: now,
      );

  BookCopy copyWith({
    String? title,
    String? subtitle,
    List<String>? authors,
    String? publisher,
    String? publicationDate,
    String? language,
    String? format,
    Object? referenceCoverUrl = _unset,
    Map<String, String>? metadataSources,
    String? location,
    int? quantity,
    String? notes,
    BookCondition? condition,
    Object? priceMinor = _unset,
    String? currency,
    CollectibleRiskLevel? riskLevel,
    List<String>? riskReasons,
    bool? watchlistMatch,
    bool? physicalInspectionComplete,
    ListingStatus? listingStatus,
    DateTime? updatedAt,
    int? revision,
  }) => BookCopy(
    id: id,
    sku: sku,
    rawBarcode: rawBarcode,
    isbn10: isbn10,
    isbn13: isbn13,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    authors: List.unmodifiable(authors ?? this.authors),
    publisher: publisher ?? this.publisher,
    publicationDate: publicationDate ?? this.publicationDate,
    language: language ?? this.language,
    format: format ?? this.format,
    referenceCoverUrl: identical(referenceCoverUrl, _unset)
        ? this.referenceCoverUrl
        : referenceCoverUrl as String?,
    metadataSources: Map.unmodifiable(metadataSources ?? this.metadataSources),
    location: location ?? this.location,
    quantity: quantity ?? this.quantity,
    notes: notes ?? this.notes,
    condition: condition ?? this.condition,
    priceMinor: identical(priceMinor, _unset)
        ? this.priceMinor
        : priceMinor as int?,
    currency: currency ?? this.currency,
    riskLevel: riskLevel ?? this.riskLevel,
    riskReasons: List.unmodifiable(riskReasons ?? this.riskReasons),
    watchlistMatch: watchlistMatch ?? this.watchlistMatch,
    physicalInspectionComplete:
        physicalInspectionComplete ?? this.physicalInspectionComplete,
    listingStatus: listingStatus ?? this.listingStatus,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    revision: revision ?? (this.revision + 1),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sku': sku,
    'raw_barcode': rawBarcode,
    'isbn_10': isbn10,
    'isbn_13': isbn13,
    'title': title,
    'subtitle': subtitle,
    'authors': authors,
    'publisher': publisher,
    'publication_date': publicationDate,
    'language': language,
    'format': format,
    'reference_cover_url': referenceCoverUrl,
    'metadata_sources': metadataSources,
    'location': location,
    'quantity': quantity,
    'notes': notes,
    'condition': condition.name,
    'price_minor': priceMinor,
    'currency': currency,
    'risk_level': riskLevel.name,
    'risk_reasons': riskReasons,
    'watchlist_match': watchlistMatch,
    'physical_inspection_complete': physicalInspectionComplete,
    'listing_status': listingStatus.name,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'revision': revision,
  };

  factory BookCopy.fromJson(Map<String, Object?> json) {
    String text(String key, [String fallback = '']) =>
        json[key]?.toString() ?? fallback;
    List<String> strings(String key) =>
        (json[key] as List<Object?>? ?? const [])
            .map((v) => v.toString())
            .toList();
    T enumValue<T extends Enum>(List<T> values, String key, T fallback) =>
        values.where((value) => value.name == json[key]).firstOrNull ??
        fallback;

    final created =
        DateTime.tryParse(text('created_at')) ?? DateTime.now().toUtc();
    final id = text('id');
    if (id.isEmpty) throw const FormatException('Book copy ID is missing.');

    return BookCopy(
      id: id,
      sku: text('sku'),
      rawBarcode: text('raw_barcode', text('isbn_13')),
      isbn10: json['isbn_10']?.toString(),
      isbn13: text('isbn_13'),
      title: text('title'),
      subtitle: text('subtitle'),
      authors: strings('authors'),
      publisher: text('publisher'),
      publicationDate: text('publication_date'),
      language: text('language'),
      format: text('format'),
      referenceCoverUrl: json['reference_cover_url']?.toString(),
      metadataSources:
          (json['metadata_sources'] as Map<Object?, Object?>? ?? const {}).map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ),
      location: text('location'),
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      notes: text('notes'),
      condition: enumValue(
        BookCondition.values,
        'condition',
        BookCondition.notSet,
      ),
      priceMinor: (json['price_minor'] as num?)?.toInt(),
      currency: text('currency', 'EUR'),
      riskLevel: enumValue(
        CollectibleRiskLevel.values,
        'risk_level',
        CollectibleRiskLevel.normal,
      ),
      riskReasons: strings('risk_reasons'),
      watchlistMatch: json['watchlist_match'] == true,
      physicalInspectionComplete: json['physical_inspection_complete'] == true,
      listingStatus: enumValue(
        ListingStatus.values,
        'listing_status',
        ListingStatus.draft,
      ),
      createdAt: created,
      updatedAt: DateTime.tryParse(text('updated_at')) ?? created,
      revision: (json['revision'] as num?)?.toInt() ?? 1,
    );
  }

  static const _unset = Object();
}
