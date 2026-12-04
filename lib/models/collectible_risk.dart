import 'dart:collection';

import 'isbn_identifier.dart';

enum CollectibleRiskLevel {
  normal,
  check,
  review,
  high;

  String get displayLabel => switch (this) {
    CollectibleRiskLevel.normal => 'NORMAL',
    CollectibleRiskLevel.check => 'CHECK CONDITION',
    CollectibleRiskLevel.review => 'REVIEW EDITION',
    CollectibleRiskLevel.high => 'HIGH-VALUE VARIANT POSSIBLE',
  };

  static CollectibleRiskLevel fromCsv(String value) {
    return switch (value.trim().toUpperCase()) {
      'NORMAL' => CollectibleRiskLevel.normal,
      'CHECK' || 'CHECK CONDITION' => CollectibleRiskLevel.check,
      'REVIEW' || 'REVIEW EDITION' => CollectibleRiskLevel.review,
      'HIGH' ||
      'RED' ||
      'HIGH-VALUE VARIANT POSSIBLE' => CollectibleRiskLevel.high,
      'AMBER' => CollectibleRiskLevel.review,
      _ => throw FormatException('Unknown collectible risk level: $value'),
    };
  }
}

class CollectibleWatchlistEntry {
  const CollectibleWatchlistEntry({
    required this.priority,
    required this.title,
    required this.author,
    required this.publisherYear,
    required this.isbn10,
    required this.isbn13,
    required this.valuableState,
    required this.screeningValue,
    required this.manualCheck,
    required this.source,
    required this.presentInOldScans,
  });

  final String priority;
  final String title;
  final String author;
  final String publisherYear;
  final String isbn10;
  final String isbn13;
  final String valuableState;
  final String screeningValue;
  final String manualCheck;
  final String source;
  final bool presentInOldScans;

  CollectibleRiskLevel get riskLevel => CollectibleRiskLevel.fromCsv(priority);

  bool matches(IsbnIdentifier identifier) {
    return (identifier.isbn13 != null && identifier.isbn13 == isbn13) ||
        (identifier.isbn10 != null && identifier.isbn10 == isbn10) ||
        identifier.ean13 == isbn13;
  }
}

enum CollectibleMetadataField { title, author, publisher, description }

class CollectibleHeuristicRule {
  CollectibleHeuristicRule({
    required this.id,
    required this.enabled,
    required this.riskLevel,
    required Iterable<CollectibleMetadataField> fields,
    required Iterable<String> allTerms,
    required Iterable<String> anyTerms,
    required this.reason,
  }) : fields = UnmodifiableListView(fields.toList(growable: false)),
       allTerms = UnmodifiableListView(allTerms.toList(growable: false)),
       anyTerms = UnmodifiableListView(anyTerms.toList(growable: false));

  final String id;
  final bool enabled;
  final CollectibleRiskLevel riskLevel;
  final List<CollectibleMetadataField> fields;
  final List<String> allTerms;
  final List<String> anyTerms;
  final String reason;
}

class CollectibleRiskAssessment {
  CollectibleRiskAssessment({
    required this.level,
    required Iterable<String> reasons,
    required Iterable<CollectibleWatchlistEntry> watchlistMatches,
    required Iterable<String> matchedRuleIds,
  }) : reasons = UnmodifiableListView(reasons.toList(growable: false)),
       watchlistMatches = UnmodifiableListView(
         watchlistMatches.toList(growable: false),
       ),
       matchedRuleIds = UnmodifiableListView(
         matchedRuleIds.toList(growable: false),
       );

  factory CollectibleRiskAssessment.normal() => CollectibleRiskAssessment(
    level: CollectibleRiskLevel.normal,
    reasons: const [],
    watchlistMatches: const [],
    matchedRuleIds: const [],
  );

  final CollectibleRiskLevel level;
  final List<String> reasons;
  final List<CollectibleWatchlistEntry> watchlistMatches;
  final List<String> matchedRuleIds;

  bool get hasWatchlistMatch => watchlistMatches.isNotEmpty;
  bool get requiresPhysicalInspection => level != CollectibleRiskLevel.normal;

  String get guidance => switch (level) {
    CollectibleRiskLevel.normal =>
      'No collectible warning was found by the local screening rules.',
    CollectibleRiskLevel.check =>
      'Check this copy\'s condition before setting the seller price.',
    CollectibleRiskLevel.review =>
      'Review the physical edition details before setting the seller price.',
    CollectibleRiskLevel.high =>
      'A high-value physical variant may share this ISBN. A generic ISBN '
          'price may be misleading.',
  };
}
