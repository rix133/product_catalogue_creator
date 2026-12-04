import 'dart:collection';

import 'package:flutter/services.dart';

import '../models/collectible_risk.dart';
import 'collectible_risk_classifier.dart';
import 'collectible_risk_csv.dart';

class CollectibleRiskAssets {
  CollectibleRiskAssets({
    required Iterable<CollectibleWatchlistEntry> watchlist,
    required Iterable<CollectibleHeuristicRule> heuristicRules,
  }) : watchlist = UnmodifiableListView(watchlist.toList(growable: false)),
       heuristicRules = UnmodifiableListView(
         heuristicRules.toList(growable: false),
       );

  final List<CollectibleWatchlistEntry> watchlist;
  final List<CollectibleHeuristicRule> heuristicRules;

  CollectibleRiskClassifier createClassifier() => CollectibleRiskClassifier(
    watchlist: watchlist,
    heuristicRules: heuristicRules,
  );
}

/// Loads the editable CSV rules bundled with the app on mobile and web.
class CollectibleRiskAssetLoader {
  CollectibleRiskAssetLoader({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  static const watchlistAssetPath =
      'development_info/high_value_isbn_watchlist.csv';
  static const heuristicsAssetPath = 'assets/data/collectible_heuristics.csv';

  final AssetBundle _bundle;

  Future<CollectibleRiskAssets> load() async {
    final sources = await Future.wait([
      _bundle.loadString(watchlistAssetPath),
      _bundle.loadString(heuristicsAssetPath),
    ]);

    return CollectibleRiskAssets(
      watchlist: const CollectibleWatchlistCsvParser().parse(sources[0]),
      heuristicRules: const CollectibleHeuristicsCsvParser().parse(sources[1]),
    );
  }

  Future<CollectibleRiskClassifier> loadClassifier() async =>
      (await load()).createClassifier();
}
