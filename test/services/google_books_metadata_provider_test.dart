import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:product_catalogue_creator/models/book_metadata.dart';
import 'package:product_catalogue_creator/services/metadata/google_books_metadata_provider.dart';

void main() {
  const isbn = '9780747532743';

  test('filters search results by exact industry identifier', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'www.googleapis.com');
      expect(request.url.path, '/books/v1/volumes');
      expect(request.url.queryParameters['q'], 'isbn:$isbn');
      expect(request.url.queryParameters['maxResults'], '10');
      expect(request.url.queryParameters['printType'], 'books');
      return http.Response(
        jsonEncode(<String, Object>{
          'totalItems': 2,
          'items': <Object>[
            <String, Object>{
              'id': 'wrong',
              'volumeInfo': <String, Object>{
                'title': 'Wrong edition',
                'industryIdentifiers': <Object>[
                  <String, String>{
                    'type': 'ISBN_13',
                    'identifier': '9780747532699',
                  },
                ],
              },
            },
            <String, Object>{
              'id': 'exact',
              'volumeInfo': <String, Object>{
                'title': "Harry Potter and the Philosopher's Stone",
                'authors': <String>['J. K. Rowling'],
                'publisher': 'Bloomsbury',
                'publishedDate': '1997-06-26',
                'language': 'en',
                'industryIdentifiers': <Object>[
                  <String, String>{'type': 'ISBN_13', 'identifier': isbn},
                ],
                'imageLinks': <String, String>{
                  'thumbnail': 'http://books.google.com/cover.jpg',
                },
                'infoLink': 'http://books.google.com/books?id=exact',
              },
              'saleInfo': <String, Object>{
                'saleability': 'FOR_SALE',
                'retailPrice': <String, Object>{
                  'amount': 11,
                  'currencyCode': 'GBP',
                },
              },
            },
          ],
        }),
        200,
      );
    });

    final metadata = await GoogleBooksMetadataProvider(
      client: client,
      now: () => DateTime.utc(2026, 8, 27),
    ).lookup(isbn);

    expect(metadata, isNotNull);
    expect(metadata!.title, "Harry Potter and the Philosopher's Stone");
    expect(metadata.authors, <String>['J. K. Rowling']);
    expect(metadata.publisher, 'Bloomsbury');
    expect(metadata.publicationDate, '1997-06-26');
    expect(metadata.language, 'en');
    expect(metadata.format, isNull);
    expect(metadata.referenceCoverUri?.scheme, 'https');
    expect(
      metadata.provenanceFor(BookMetadataField.title)?.providerId,
      GoogleBooksMetadataProvider.id,
    );
  });

  test('returns null when search results have no exact ISBN match', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode(<String, Object>{
          'items': <Object>[
            <String, Object>{
              'volumeInfo': <String, Object>{
                'title': 'A near result',
                'industryIdentifiers': <Object>[
                  <String, String>{
                    'type': 'ISBN_13',
                    'identifier': '9780747532699',
                  },
                ],
              },
            },
          ],
        }),
        200,
      ),
    );

    final result = await GoogleBooksMetadataProvider(
      client: client,
    ).lookup(isbn);

    expect(result, isNull);
  });
}
