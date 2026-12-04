/// Bibliographic fields that can be populated by an external metadata source.
enum BookMetadataField {
  title,
  subtitle,
  authors,
  publisher,
  publicationDate,
  language,
  format,
  referenceCover,
}

/// Records where and when a bibliographic field was retrieved.
///
/// A reference cover is only a metadata hint. It must never be treated as a
/// photograph of the physical copy.
class MetadataProvenance {
  const MetadataProvenance({
    required this.providerId,
    required this.providerLabel,
    required this.sourceUri,
    required this.retrievedAt,
  });

  final String providerId;
  final String providerLabel;
  final Uri sourceUri;
  final DateTime retrievedAt;
}

/// Editable bibliographic facts returned for one exact, canonical ISBN.
///
/// Seller price and marketplace listings deliberately do not belong here.
class BookMetadata {
  BookMetadata({
    required this.isbn,
    this.title,
    this.subtitle,
    List<String> authors = const <String>[],
    this.publisher,
    this.publicationDate,
    this.language,
    this.format,
    this.referenceCoverUri,
    Map<BookMetadataField, MetadataProvenance> provenance =
        const <BookMetadataField, MetadataProvenance>{},
  }) : authors = List<String>.unmodifiable(authors),
       provenance = Map<BookMetadataField, MetadataProvenance>.unmodifiable(
         provenance,
       );

  final String isbn;
  final String? title;
  final String? subtitle;
  final List<String> authors;
  final String? publisher;
  final String? publicationDate;
  final String? language;
  final String? format;
  final Uri? referenceCoverUri;
  final Map<BookMetadataField, MetadataProvenance> provenance;

  MetadataProvenance? provenanceFor(BookMetadataField field) =>
      provenance[field];

  Set<String> get sourceIds => Set<String>.unmodifiable(
    provenance.values.map((source) => source.providerId),
  );

  bool get hasAnyFacts =>
      _hasText(title) ||
      _hasText(subtitle) ||
      authors.isNotEmpty ||
      _hasText(publisher) ||
      _hasText(publicationDate) ||
      _hasText(language) ||
      _hasText(format) ||
      referenceCoverUri != null;

  /// Keeps existing facts and fills only their missing values from [fallback].
  ///
  /// This priority rule prevents a lower-priority provider from silently
  /// replacing data already selected from a higher-priority provider.
  BookMetadata mergeMissing(BookMetadata fallback) {
    if (isbn != fallback.isbn) {
      throw ArgumentError.value(
        fallback.isbn,
        'fallback.isbn',
        'Cannot merge metadata for a different ISBN.',
      );
    }

    final useFallbackTitle = !_hasText(title) && _hasText(fallback.title);
    final useFallbackSubtitle =
        !_hasText(subtitle) && _hasText(fallback.subtitle);
    final useFallbackAuthors = authors.isEmpty && fallback.authors.isNotEmpty;
    final useFallbackPublisher =
        !_hasText(publisher) && _hasText(fallback.publisher);
    final useFallbackPublicationDate =
        !_hasText(publicationDate) && _hasText(fallback.publicationDate);
    final useFallbackLanguage =
        !_hasText(language) && _hasText(fallback.language);
    final useFallbackFormat = !_hasText(format) && _hasText(fallback.format);
    final useFallbackCover =
        referenceCoverUri == null && fallback.referenceCoverUri != null;

    final mergedProvenance = Map<BookMetadataField, MetadataProvenance>.of(
      provenance,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.title,
      useFallbackTitle,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.subtitle,
      useFallbackSubtitle,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.authors,
      useFallbackAuthors,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.publisher,
      useFallbackPublisher,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.publicationDate,
      useFallbackPublicationDate,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.language,
      useFallbackLanguage,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.format,
      useFallbackFormat,
    );
    _inheritProvenance(
      mergedProvenance,
      fallback,
      BookMetadataField.referenceCover,
      useFallbackCover,
    );

    return BookMetadata(
      isbn: isbn,
      title: useFallbackTitle ? fallback.title : title,
      subtitle: useFallbackSubtitle ? fallback.subtitle : subtitle,
      authors: useFallbackAuthors ? fallback.authors : authors,
      publisher: useFallbackPublisher ? fallback.publisher : publisher,
      publicationDate: useFallbackPublicationDate
          ? fallback.publicationDate
          : publicationDate,
      language: useFallbackLanguage ? fallback.language : language,
      format: useFallbackFormat ? fallback.format : format,
      referenceCoverUri: useFallbackCover
          ? fallback.referenceCoverUri
          : referenceCoverUri,
      provenance: mergedProvenance,
    );
  }

  static void _inheritProvenance(
    Map<BookMetadataField, MetadataProvenance> target,
    BookMetadata fallback,
    BookMetadataField field,
    bool useFallback,
  ) {
    if (!useFallback) {
      return;
    }
    target.remove(field);
    final source = fallback.provenance[field];
    if (source != null) {
      target[field] = source;
    }
  }

  static bool _hasText(String? value) => value?.trim().isNotEmpty ?? false;
}
