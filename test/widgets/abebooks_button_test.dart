import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:product_catalogue_creator/widgets/abebooks_button.dart';

void main() {
  testWidgets(
    'has an accessible label, large target, and launches exact ISBN',
    (tester) async {
      final semantics = tester.ensureSemantics();
      Uri? launchedUri;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AbeBooksButton(
              isbn: '9780747532743',
              launcher: (uri) async {
                launchedUri = uri;
                return true;
              },
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('Compare this ISBN on AbeBooks'), findsOne);
      expect(
        tester.getSize(find.byType(OutlinedButton)).height,
        greaterThanOrEqualTo(56),
      );

      await tester.tap(find.text('Compare on AbeBooks'));
      await tester.pump();

      expect(launchedUri?.queryParameters['isbn'], '9780747532743');
      semantics.dispose();
    },
  );

  testWidgets('shows an actionable message when the link cannot open', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AbeBooksButton(
            isbn: '9780747532743',
            launcher: (_) async => false,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Compare on AbeBooks'));
    await tester.pump();

    expect(
      find.text(
        'Could not open AbeBooks. Check your connection and try again.',
      ),
      findsOne,
    );
  });
}
