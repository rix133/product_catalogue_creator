final RegExp _canonicalIsbnPattern = RegExp(r'^(?:\d{13}|\d{9}[\dX])$');

/// Checks only the canonical shape expected at the metadata boundary.
///
/// Cleanup, checksum validation, and ISBN-10/13 conversion belong to the ISBN
/// domain model. Keeping them out of this network layer avoids a second,
/// competing normalizer.
bool isCanonicalIsbnLookupInput(String value) =>
    _canonicalIsbnPattern.hasMatch(value);

void requireCanonicalIsbnLookupInput(String value) {
  if (!isCanonicalIsbnLookupInput(value)) {
    throw ArgumentError.value(
      value,
      'canonicalIsbn',
      'Expected a canonical 10- or 13-character ISBN.',
    );
  }
}

bool containsExactIsbn(Iterable<String> identifiers, String canonicalIsbn) =>
    identifiers.any((identifier) => identifier == canonicalIsbn);
