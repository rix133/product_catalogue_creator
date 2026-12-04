/// Selects between the user's real book library and an isolated practice
/// database. Each workspace stores its records and photos in a separate local
/// database file so testing never mixes with real inventory.
enum CatalogueWorkspace {
  real(
    databaseName: 'book_catalogue',
    label: 'Real library',
    shortLabel: 'Real',
    fileTag: 'library',
    isTest: false,
  ),
  test(
    databaseName: 'book_catalogue_test',
    label: 'Test mode',
    shortLabel: 'Test',
    fileTag: 'TEST',
    isTest: true,
  );

  const CatalogueWorkspace({
    required this.databaseName,
    required this.label,
    required this.shortLabel,
    required this.fileTag,
    required this.isTest,
  });

  final String databaseName;
  final String label;
  final String shortLabel;
  final String fileTag;
  final bool isTest;
}
