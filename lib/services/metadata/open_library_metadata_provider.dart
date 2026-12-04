import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/book_metadata.dart';
import 'book_metadata_provider.dart';
import 'canonical_isbn_input.dart';
import 'metadata_parsing.dart';

class OpenLibraryMetadataProvider implements BookMetadataProvider {
  OpenLibraryMetadataProvider({
    required http.Client client,
    DateTime Function()? now,
  }) : _client = client,
       _now = now ?? DateTime.now;

  static const String id = 'open_library';
  static const String label = 'Open Library';

  final http.Client _client;
  final DateTime Function() _now;

  @override
  String get providerId => id;

  Uri buildRequestUri(String canonicalIsbn) {
    requireCanonicalIsbnLookupInput(canonicalIsbn);
    return Uri.https('openlibrary.org', '/api/books', <String, String>{
      'bibkeys': 'ISBN:$canonicalIsbn',
      'jscmd': 'data',
      'format': 'json',
    });
  }

  @override
  Future<BookMetadata?> lookup(String canonicalIsbn) async {
    final requestUri = buildRequestUri(canonicalIsbn);
    late http.Response response;
    try {
      response = await _client
          .get(requestUri)
          .timeout(const Duration(seconds: 12));
    } on Exception catch (error) {
      throw BookMetadataProviderException(
        providerId: id,
        message: 'The metadata request failed.',
        cause: error,
      );
    }

    if (response.statusCode == 404) {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BookMetadataProviderException(
        providerId: id,
        message: 'Open Library returned an unsuccessful response.',
        statusCode: response.statusCode,
      );
    }

    final Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      final map = stringKeyedMap(decoded);
      if (map == null) {
        throw const FormatException('Expected a JSON object.');
      }
      payload = map;
    } on FormatException catch (error) {
      throw BookMetadataProviderException(
        providerId: id,
        message: 'Open Library returned invalid JSON.',
        cause: error,
      );
    }

    final book = stringKeyedMap(payload['ISBN:$canonicalIsbn']);
    if (book == null || !_hasExactRequestedIsbn(book, canonicalIsbn)) {
      return null;
    }

    final title = nonEmptyString(book['title']);
    final subtitle = nonEmptyString(book['subtitle']);
    final authors = _namedValues(book['authors']);
    final publishers = _namedValues(book['publishers']);
    final publisher = publishers.isEmpty ? null : publishers.first;
    final publicationDate = nonEmptyString(book['publish_date']);
    final language = _firstLanguage(book['languages']);
    final format = nonEmptyString(book['physical_format']);
    final referenceCoverUri = _coverUri(book['cover']);
    final source = MetadataProvenance(
      providerId: id,
      providerLabel: label,
      sourceUri: Uri.https('openlibrary.org', '/isbn/$canonicalIsbn'),
      retrievedAt: _now().toUtc(),
    );

    return BookMetadata(
      isbn: canonicalIsbn,
      title: title,
      subtitle: subtitle,
      authors: authors,
      publisher: publisher,
      publicationDate: publicationDate,
      language: language,
      format: format,
      referenceCoverUri: referenceCoverUri,
      provenance: _provenanceFor(
        source: source,
        title: title,
        subtitle: subtitle,
        authors: authors,
        publisher: publisher,
        publicationDate: publicationDate,
        language: language,
        format: format,
        cover: referenceCoverUri,
      ),
    );
  }

  static bool _hasExactRequestedIsbn(
    Map<String, dynamic> book,
    String canonicalIsbn,
  ) {
    final identifiers = stringKeyedMap(book['identifiers']);
    if (identifiers == null) {
      return false;
    }
    final returned = <String>[
      ...objectList(identifiers['isbn_10']).whereType<String>(),
      ...objectList(identifiers['isbn_13']).whereType<String>(),
    ];
    return containsExactIsbn(returned, canonicalIsbn);
  }

  static List<String> _namedValues(Object? value) => objectList(value)
      .map(stringKeyedMap)
      .whereType<Map<String, dynamic>>()
      .map((entry) => nonEmptyString(entry['name']))
      .whereType<String>()
      .toList(growable: false);

  static String? _firstLanguage(Object? value) {
    for (final item in objectList(value)) {
      final language = stringKeyedMap(item);
      if (language == null) {
        continue;
      }
      final name = nonEmptyString(language['name']);
      if (name != null) {
        return name;
      }
      final key = nonEmptyString(language['key']);
      if (key != null) {
        return key.split('/').last;
      }
    }
    return null;
  }

  static Uri? _coverUri(Object? value) {
    final cover = stringKeyedMap(value);
    if (cover == null) {
      return null;
    }
    return safeHttpUri(cover['large']) ??
        safeHttpUri(cover['medium']) ??
        safeHttpUri(cover['small']);
  }

  static Map<BookMetadataField, MetadataProvenance> _provenanceFor({
    required MetadataProvenance source,
    required String? title,
    required String? subtitle,
    required List<String> authors,
    required String? publisher,
    required String? publicationDate,
    required String? language,
    required String? format,
    required Uri? cover,
  }) => <BookMetadataField, MetadataProvenance>{
    if (title != null) BookMetadataField.title: source,
    if (subtitle != null) BookMetadataField.subtitle: source,
    if (authors.isNotEmpty) BookMetadataField.authors: source,
    if (publisher != null) BookMetadataField.publisher: source,
    if (publicationDate != null) BookMetadataField.publicationDate: source,
    if (language != null) BookMetadataField.language: source,
    if (format != null) BookMetadataField.format: source,
    if (cover != null) BookMetadataField.referenceCover: source,
  };
}
