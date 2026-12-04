import 'metadata/canonical_isbn_input.dart';

/// Builds a user-initiated AbeBooks ISBN search without fetching listing data.
class AbeBooksUrlBuilder {
  const AbeBooksUrlBuilder();

  Uri searchByIsbn(String canonicalIsbn) {
    requireCanonicalIsbnLookupInput(canonicalIsbn);
    return Uri.https(
      'www.abebooks.com',
      '/servlet/SearchResults',
      <String, String>{'isbn': canonicalIsbn},
    );
  }
}
