import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/main.dart';

void main() {
  testWidgets('app shell uses readable type and a large primary target', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MyApp(
        home: Scaffold(
          body: Center(
            child: FilledButton(onPressed: null, child: Text('Primary action')),
          ),
        ),
      ),
    );

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'Book Catalogue 2');
    expect(app.theme?.textTheme.bodyMedium?.fontSize, greaterThanOrEqualTo(18));
    expect(
      tester.getSize(find.byType(FilledButton)).height,
      greaterThanOrEqualTo(56),
    );
    expect(find.text('Primary action'), findsOneWidget);
  });
}
