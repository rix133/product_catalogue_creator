import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/services/book_photo_service.dart';
import 'package:product_catalogue_creator/widgets/book_photo_picker.dart';

void main() {
  testWidgets('requires a role and sends it with the requested source', (
    tester,
  ) async {
    final acquirer = _FakeAcquirer();
    BookPhoto? saved;
    await tester.pumpWidget(
      _app(
        BookPhotoPicker(
          bookId: 'copy-1',
          sku: 'BOOK-1',
          photos: const [],
          acquirer: acquirer,
          onPhotoAdded: (photo) => saved = photo,
        ),
      ),
    );

    expect(find.text('Take front cover photo'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<BookPhotoRole>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spine').last);
    await tester.pumpAndSettle();
    expect(find.text('Take spine photo'), findsOneWidget);

    await tester.tap(find.text('Take spine photo'));
    await tester.pumpAndSettle();

    expect(acquirer.bookId, 'copy-1');
    expect(acquirer.sku, 'BOOK-1');
    expect(acquirer.role, BookPhotoRole.spine);
    expect(acquirer.source, PhysicalPhotoSource.camera);
    expect(saved?.role, BookPhotoRole.spine);
  });

  testWidgets('cancel leaves the catalogue unchanged', (tester) async {
    var callbackCount = 0;
    await tester.pumpWidget(
      _app(
        BookPhotoPicker(
          bookId: 'copy-1',
          sku: 'BOOK-1',
          photos: const [],
          acquirer: _FakeAcquirer(cancel: true),
          onPhotoAdded: (_) => callbackCount++,
          cameraEnabled: false,
        ),
      ),
    );

    expect(find.textContaining('Take '), findsNothing);
    await tester.tap(find.text('Choose existing photo'));
    await tester.pumpAndSettle();

    expect(callbackCount, 0);
  });

  testWidgets(
    'gallery labels physical photos and offers a labelled remove action',
    (tester) async {
      final photo = _photo(BookPhotoRole.editionPage);
      BookPhoto? removed;
      await tester.pumpWidget(
        _app(
          BookPhotoPicker(
            bookId: 'copy-1',
            sku: 'BOOK-1',
            photos: [photo],
            acquirer: _FakeAcquirer(),
            onPhotoAdded: (_) {},
            onPhotoRemoved: (photo) => removed = photo,
          ),
        ),
      );

      expect(
        _semanticsLabel('Photos of this physical book copy'),
        findsOneWidget,
      );
      expect(
        _semanticsLabel('Edition / copyright page photo of this physical book'),
        findsOneWidget,
      );
      expect(find.text('Edition / copyright page'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove edition / copyright page photo'));
      await tester.pumpAndSettle();
      expect(removed, same(photo));
    },
  );

  testWidgets('shows a live, actionable processing error', (tester) async {
    await tester.pumpWidget(
      _app(
        BookPhotoPicker(
          bookId: 'copy-1',
          sku: 'BOOK-1',
          photos: const [],
          acquirer: _FakeAcquirer(
            error: const BookPhotoException(
              BookPhotoFailure.inputTooLarge,
              'That photo file is too large. Choose a smaller image.',
            ),
          ),
          onPhotoAdded: (_) {},
        ),
      ),
    );

    await tester.tap(find.text('Choose existing photo'));
    await tester.pumpAndSettle();

    expect(
      find.text('That photo file is too large. Choose a smaller image.'),
      findsOneWidget,
    );
  });
}

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(
    useMaterial3: true,
    textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 18)),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
    ),
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

Finder _semanticsLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

BookPhoto _photo(BookPhotoRole role) {
  final image = image_lib.Image(width: 2, height: 2);
  return BookPhoto(
    id: 'photo-1',
    bookId: 'copy-1',
    role: role,
    fileName: 'book-1-copy-1-${role.name}-photo-1.jpg',
    mimeType: 'image/jpeg',
    bytes: image_lib.encodeJpg(image),
    createdAt: DateTime.utc(2026, 8, 31),
  );
}

class _FakeAcquirer implements BookPhotoAcquirer {
  _FakeAcquirer({this.cancel = false, this.error});

  final bool cancel;
  final Object? error;
  String? bookId;
  String? sku;
  BookPhotoRole? role;
  PhysicalPhotoSource? source;

  @override
  Future<BookPhoto?> acquire({
    required String bookId,
    required String sku,
    required BookPhotoRole role,
    required PhysicalPhotoSource source,
    String caption = '',
  }) async {
    this.bookId = bookId;
    this.sku = sku;
    this.role = role;
    this.source = source;
    if (error != null) throw error!;
    if (cancel) return null;
    return _photo(role);
  }
}
