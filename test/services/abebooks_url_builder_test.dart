import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/services/abebooks_url_builder.dart';

void main() {
  const builder = AbeBooksUrlBuilder();

  test('builds a secure ISBN-only AbeBooks search', () {
    final uri = builder.searchByIsbn('9780747532743');

    expect(uri.scheme, 'https');
    expect(uri.host, 'www.abebooks.com');
    expect(uri.path, '/servlet/SearchResults');
    expect(uri.queryParameters, <String, String>{'isbn': '9780747532743'});
  });

  test('rejects input that has not passed canonical ISBN normalization', () {
    expect(
      () => builder.searchByIsbn('978-0-7475-3274-3'),
      throwsArgumentError,
    );
  });
}
