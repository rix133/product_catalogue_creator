import 'dart:collection';

import '../models/collectible_risk.dart';
import '../models/isbn_identifier.dart';

/// Deterministic local screening that is intentionally independent of prices.
class CollectibleRiskClassifier {
  CollectibleRiskClassifier({
    required Iterable<CollectibleWatchlistEntry> watchlist,
    required Iterable<CollectibleHeuristicRule> heuristicRules,
  }) : watchlist = UnmodifiableListView(watchlist.toList(growable: false)),
       heuristicRules = UnmodifiableListView(
         heuristicRules.toList(growable: false),
       );

  final List<CollectibleWatchlistEntry> watchlist;
  final List<CollectibleHeuristicRule> heuristicRules;

  CollectibleRiskAssessment classify({
    IsbnIdentifier? identifier,
    String title = '',
    String author = '',
    String publisher = '',
    String description = '',
  }) {
    var level = CollectibleRiskLevel.normal;
    final reasons = <String>[];
    final watchlistMatches = <CollectibleWatchlistEntry>[];
    final matchedRuleIds = <String>[];

    if (identifier != null) {
      for (final entry in watchlist) {
        if (!entry.matches(identifier)) continue;

        watchlistMatches.add(entry);
        level = _higher(level, entry.riskLevel);
        reasons.add('Watchlist match for ${entry.title}: ${entry.manualCheck}');
      }
    }

    final metadata = <CollectibleMetadataField, String>{
      CollectibleMetadataField.title: title,
      CollectibleMetadataField.author: author,
      CollectibleMetadataField.publisher: publisher,
      CollectibleMetadataField.description: description,
    };

    for (final rule in heuristicRules) {
      if (!rule.enabled || !_matches(rule, metadata)) continue;

      matchedRuleIds.add(rule.id);
      level = _higher(level, rule.riskLevel);
      reasons.add(rule.reason);
    }

    if (level == CollectibleRiskLevel.normal) {
      return CollectibleRiskAssessment.normal();
    }

    return CollectibleRiskAssessment(
      level: level,
      reasons: reasons.toSet(),
      watchlistMatches: watchlistMatches,
      matchedRuleIds: matchedRuleIds,
    );
  }

  bool _matches(
    CollectibleHeuristicRule rule,
    Map<CollectibleMetadataField, String> metadata,
  ) {
    final searchableText = rule.fields
        .map((field) => metadata[field] ?? '')
        .join('\n')
        .toLowerCase();

    final matchesAll = rule.allTerms.every(searchableText.contains);
    final matchesAny =
        rule.anyTerms.isEmpty || rule.anyTerms.any(searchableText.contains);
    return matchesAll && matchesAny;
  }

  CollectibleRiskLevel _higher(
    CollectibleRiskLevel current,
    CollectibleRiskLevel candidate,
  ) => candidate.index > current.index ? candidate : current;
}
