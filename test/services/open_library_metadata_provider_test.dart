import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';
import 'package:product_catalogue_creator/services/metadata/book_metadata_provider.dart';
import 'package:product_catalogue_creator/services/metadata/open_library_metadata_provider.dart';

void main() {
  const isbn = '9780747532743';
  final retrievedAt = DateTime.utc(2026, 8, 27, 12);

  test('requests and maps only the exact requested ISBN', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'openlibrary.org');
      expect(request.url.path, '/api/books');
      expect(request.url.queryParameters['bibkeys'], 'ISBN:$isbn');
      expect(request.url.queryParameters['jscmd'], 'data');
      expect(request.url.queryParameters['format'], 'json');
      return http.Response(
        jsonEncode(<String, Object>{
          'ISBN:$isbn': <String, Object>{
            'title': "Harry Potter and the Philosopher's Stone",
            'subtitle': 'Book One',
            'authors': <Object>[
              <String, String>{'name': 'J. K. Rowling'},
            ],
            'publishers': <Object>[
              <String, String>{'name': 'Bloomsbury'},
            ],
            'publish_date': '1997',
            'physical_format': 'Paperback',
            'languages': <Object>[
              <String, String>{'key': '/languages/eng'},
            ],
            'identifiers': <String, Object>{
              'isbn_10': <String>['0747532745'],
              'isbn_13': <String>[isbn],
            },
            'cover': <String, String>{
              'large': 'http://covers.openlibrary.org/b/id/123-L.jpg',
            },
          },
        }),
        200,
      );
    });
    final provider = OpenLibraryMetadataProvider(
      client: client,
      now: () => retrievedAt,
    );

    final metadata = await provider.lookup(isbn);

    expect(metadata, isNotNull);
    expect(metadata!.isbn, isbn);
    expect(metadata.title, "Harry Potter and the Philosopher's Stone");
    expect(metadata.subtitle, 'Book One');
    expect(metadata.authors, <String>['J. K. Rowling']);
    expect(metadata.publisher, 'Bloomsbury');
    expect(metadata.publicationDate, '1997');
    expect(metadata.language, 'eng');
    expect(metadata.format, 'Paperback');
    expect(metadata.referenceCoverUri?.scheme, 'https');
    final titleSource = metadata.provenanceFor(BookMetadataField.title);
    expect(titleSource?.providerId, OpenLibraryMetadataProvider.id);
    expect(titleSource?.retrievedAt, retrievedAt);
  });

  test('rejects a payload whose identifiers do not contain the ISBN', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode(<String, Object>{
          'ISBN:$isbn': <String, Object>{
            'title': 'Wrong edition',
            'identifiers': <String, Object>{
              'isbn_13': <String>['9780747532699'],
            },
          },
        }),
        200,
      ),
    );

    final result = await OpenLibraryMetadataProvider(
      client: client,
    ).lookup(isbn);

    expect(result, isNull);
  });

  test('reports HTTP failures without returning partial metadata', () async {
    final client = MockClient((_) async => http.Response('unavailable', 503));

    expect(
      () => OpenLibraryMetadataProvider(client: client).lookup(isbn),
      throwsA(
        isA<BookMetadataProviderException>().having(
          (error) => error.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
  });
}
