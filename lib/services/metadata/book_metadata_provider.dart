import '../../models/book_metadata.dart';

/// Replaceable source of bibliographic facts for an exact ISBN.
abstract interface class BookMetadataProvider {
  String get providerId;

  Future<BookMetadata?> lookup(String canonicalIsbn);
}

class BookMetadataProviderException implements Exception {
  const BookMetadataProviderException({
    required this.providerId,
    required this.message,
    this.statusCode,
    this.cause,
  });

  final String providerId;
  final String message;
  final int? statusCode;
  final Object? cause;

  @override
  String toString() {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    return 'BookMetadataProviderException[$providerId]$status: $message';
  }
}
