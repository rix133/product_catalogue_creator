enum IsbnIdentifierType { isbn10, isbn13, ean13 }

/// A validated, separator-free ISBN or EAN-13 value.
///
/// ISBN-10 values are converted to their ISBN-13 equivalent. ISBN-13 values
/// with the `978` prefix are also converted back to ISBN-10. A valid EAN-13
/// outside the ISBN `978`/`979` ranges remains an EAN and is never presented as
/// an ISBN.
class IsbnIdentifier {
  const IsbnIdentifier._({
    required this.rawValue,
    required this.normalizedValue,
    required this.type,
    required this.ean13,
    this.isbn10,
    this.isbn13,
  });

  final String rawValue;
  final String normalizedValue;
  final IsbnIdentifierType type;
  final String? isbn10;
  final String? isbn13;
  final String ean13;

  /// The preferred lookup key: ISBN-13/EAN-13 when available.
  String get canonicalValue => isbn13 ?? ean13;

  bool get isIsbn => isbn13 != null;

  factory IsbnIdentifier.parse(String rawValue) {
    final parsed = tryParse(rawValue);
    if (parsed == null) {
      throw FormatException('Invalid ISBN or EAN-13: $rawValue');
    }
    return parsed;
  }

  static IsbnIdentifier? tryParse(String? rawValue) {
    if (rawValue == null) return null;

    final compact = _compact(rawValue);
    if (compact.length == 10 && _hasValidIsbn10Checksum(compact)) {
      final isbn13 = _isbn10To13(compact);
      return IsbnIdentifier._(
        rawValue: rawValue,
        normalizedValue: compact,
        type: IsbnIdentifierType.isbn10,
        isbn10: compact,
        isbn13: isbn13,
        ean13: isbn13,
      );
    }

    if (compact.length == 13 &&
        RegExp(r'^\d{13}$').hasMatch(compact) &&
        _hasValidEan13Checksum(compact)) {
      final isBookland = compact.startsWith('978') || compact.startsWith('979');
      return IsbnIdentifier._(
        rawValue: rawValue,
        normalizedValue: compact,
        type: isBookland ? IsbnIdentifierType.isbn13 : IsbnIdentifierType.ean13,
        isbn10: compact.startsWith('978') ? _isbn13To10(compact) : null,
        isbn13: isBookland ? compact : null,
        ean13: compact,
      );
    }

    return null;
  }

  static String _compact(String rawValue) {
    var value = rawValue.trim().toUpperCase();
    value = value.replaceFirst(
      RegExp(r'^ISBN(?:-1[03])?\s*:?\s*', caseSensitive: false),
      '',
    );
    return value.replaceAll(RegExp(r'[\s-]'), '');
  }

  static bool _hasValidIsbn10Checksum(String value) {
    if (!RegExp(r'^\d{9}[\dX]$').hasMatch(value)) return false;

    var sum = 0;
    for (var index = 0; index < value.length; index++) {
      final digit = value[index] == 'X' ? 10 : int.parse(value[index]);
      sum += digit * (10 - index);
    }
    return sum % 11 == 0;
  }

  static bool _hasValidEan13Checksum(String value) {
    var sum = 0;
    for (var index = 0; index < value.length; index++) {
      final digit = int.parse(value[index]);
      sum += digit * (index.isEven ? 1 : 3);
    }
    return sum % 10 == 0;
  }

  static String _isbn10To13(String isbn10) {
    final firstTwelve = '978${isbn10.substring(0, 9)}';
    return '$firstTwelve${_ean13CheckDigit(firstTwelve)}';
  }

  static String _isbn13To10(String isbn13) {
    final body = isbn13.substring(3, 12);
    var sum = 0;
    for (var index = 0; index < body.length; index++) {
      sum += int.parse(body[index]) * (10 - index);
    }
    final checkValue = (11 - (sum % 11)) % 11;
    final checkDigit = checkValue == 10 ? 'X' : checkValue.toString();
    return '$body$checkDigit';
  }

  static int _ean13CheckDigit(String firstTwelve) {
    var sum = 0;
    for (var index = 0; index < firstTwelve.length; index++) {
      sum += int.parse(firstTwelve[index]) * (index.isEven ? 1 : 3);
    }
    return (10 - (sum % 10)) % 10;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IsbnIdentifier && canonicalValue == other.canonicalValue;

  @override
  int get hashCode => canonicalValue.hashCode;

  @override
  String toString() => canonicalValue;
}
