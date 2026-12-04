import 'legacy_catalogue_source_stub.dart'
    if (dart.library.io) 'legacy_catalogue_source_native.dart'
    as platform;

Future<List<Map<String, Object?>>> readLegacyCatalogue() =>
    platform.readLegacyCatalogue();
