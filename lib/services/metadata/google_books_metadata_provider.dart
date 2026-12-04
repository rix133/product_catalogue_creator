import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/book_metadata.dart';
import 'book_metadata_provider.dart';
import 'canonical_isbn_input.dart';
import 'metadata_parsing.dart';

class GoogleBooksMetadataProvider implements BookMetadataProvider {
  GoogleBooksMetadataProvider({
    required http.Client client,
    DateTime Function()? now,
    this.apiKey,
  }) : _client = client,
       _now = now ?? DateTime.now;

  static const String id = 'google_books';
  static const String label = 'Google Books';

  final http.Client _client;
  final DateTime Function() _now;
  final String? apiKey;

  @override
  String get providerId => id;

  Uri buildRequestUri(String canonicalIsbn) {
    requireCanonicalIsbnLookupInput(canonicalIsbn);
    final query = <String, String>{
      'q': 'isbn:$canonicalIsbn',
      'maxResults': '10',
      'printType': 'books',
      'projection': 'full',
    };
    if (apiKey?.trim().isNotEmpty ?? false) query['key'] = apiKey!.trim();
    return Uri.https('www.googleapis.com', '/books/v1/volumes', query);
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
        message: 'Google Books returned an unsuccessful response.',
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
        message: 'Google Books returned invalid JSON.',
        cause: error,
      );
    }

    Map<String, dynamic>? matchingItem;
    Map<String, dynamic>? matchingVolume;
    for (final rawItem in objectList(payload['items'])) {
      final item = stringKeyedMap(rawItem);
      final volume = stringKeyedMap(item?['volumeInfo']);
      if (item != null &&
          volume != null &&
          _hasExactRequestedIsbn(volume, canonicalIsbn)) {
        matchingItem = item;
        matchingVolume = volume;
        break;
      }
    }
    if (matchingItem == null || matchingVolume == null) {
      return null;
    }

    final title = nonEmptyString(matchingVolume['title']);
    final subtitle = nonEmptyString(matchingVolume['subtitle']);
    final authors = objectList(matchingVolume['authors'])
        .whereType<String>()
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    final publisher = nonEmptyString(matchingVolume['publisher']);
    final publicationDate = nonEmptyString(matchingVolume['publishedDate']);
    final language = nonEmptyString(matchingVolume['language']);
    final referenceCoverUri = _coverUri(matchingVolume['imageLinks']);
    final source = MetadataProvenance(
      providerId: id,
      providerLabel: label,
      sourceUri: _sourceUri(matchingItem, matchingVolume, requestUri),
      retrievedAt: _now().toUtc(),
    );

    // Google saleInfo is intentionally ignored. Asking/sale data must never
    // become the seller's listing price.
    return BookMetadata(
      isbn: canonicalIsbn,
      title: title,
      subtitle: subtitle,
      authors: authors,
      publisher: publisher,
      publicationDate: publicationDate,
      language: language,
      referenceCoverUri: referenceCoverUri,
      provenance: <BookMetadataField, MetadataProvenance>{
        if (title != null) BookMetadataField.title: source,
        if (subtitle != null) BookMetadataField.subtitle: source,
        if (authors.isNotEmpty) BookMetadataField.authors: source,
        if (publisher != null) BookMetadataField.publisher: source,
        if (publicationDate != null) BookMetadataField.publicationDate: source,
        if (language != null) BookMetadataField.language: source,
        if (referenceCoverUri != null) BookMetadataField.referenceCover: source,
      },
    );
  }

  static bool _hasExactRequestedIsbn(
    Map<String, dynamic> volume,
    String canonicalIsbn,
  ) {
    final returned = objectList(volume['industryIdentifiers'])
        .map(stringKeyedMap)
        .whereType<Map<String, dynamic>>()
        .map((entry) => nonEmptyString(entry['identifier']))
        .whereType<String>();
    return containsExactIsbn(returned, canonicalIsbn);
  }

  static Uri? _coverUri(Object? value) {
    final links = stringKeyedMap(value);
    if (links == null) {
      return null;
    }
    for (final key in const <String>[
      'extraLarge',
      'large',
      'medium',
      'small',
      'thumbnail',
      'smallThumbnail',
    ]) {
      final uri = safeHttpUri(links[key]);
      if (uri != null) {
        return uri;
      }
    }
    return null;
  }

  static Uri _sourceUri(
    Map<String, dynamic> item,
    Map<String, dynamic> volume,
    Uri requestUri,
  ) =>
      safeHttpUri(volume['infoLink']) ??
      safeHttpUri(item['selfLink']) ??
      requestUri;
}
