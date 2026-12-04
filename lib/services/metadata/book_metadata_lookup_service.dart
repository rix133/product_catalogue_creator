import '../../models/book_metadata.dart';
import 'book_metadata_provider.dart';
import 'canonical_isbn_input.dart';

class MetadataLookupFailure {
  const MetadataLookupFailure({required this.providerId, required this.error});

  final String providerId;
  final Object error;
}

class BookMetadataLookupResult {
  BookMetadataLookupResult({
    required this.metadata,
    required List<MetadataLookupFailure> failures,
  }) : failures = List<MetadataLookupFailure>.unmodifiable(failures);

  final BookMetadata? metadata;
  final List<MetadataLookupFailure> failures;

  bool get needsManualEntry => metadata == null;
  bool get hasProviderFailures => failures.isNotEmpty;
}

/// Queries providers in priority order and fills only missing fields.
///
/// Provider/network failures are returned as diagnostics instead of preventing
/// the local scan flow. A null metadata value signals the manual-entry fallback.
class BookMetadataLookupService {
  BookMetadataLookupService(List<BookMetadataProvider> providers)
    : providers = List<BookMetadataProvider>.unmodifiable(providers) {
    if (providers.isEmpty) {
      throw ArgumentError.value(
        providers,
        'providers',
        'At least one metadata provider is required.',
      );
    }
  }

  final List<BookMetadataProvider> providers;

  Future<BookMetadataLookupResult> lookup(String canonicalIsbn) async {
    requireCanonicalIsbnLookupInput(canonicalIsbn);
    BookMetadata? merged;
    final failures = <MetadataLookupFailure>[];

    for (final provider in providers) {
      try {
        final candidate = await provider.lookup(canonicalIsbn);
        if (candidate == null) {
          continue;
        }
        if (candidate.isbn != canonicalIsbn) {
          failures.add(
            MetadataLookupFailure(
              providerId: provider.providerId,
              error: StateError(
                'Provider returned metadata for ${candidate.isbn} instead of '
                '$canonicalIsbn.',
              ),
            ),
          );
          continue;
        }
        merged = merged == null ? candidate : merged.mergeMissing(candidate);
      } on Exception catch (error) {
        failures.add(
          MetadataLookupFailure(providerId: provider.providerId, error: error),
        );
      }
    }

    return BookMetadataLookupResult(metadata: merged, failures: failures);
  }
}
