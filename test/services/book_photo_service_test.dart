import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;
import 'package:image_picker/image_picker.dart';
import 'package:product_catalogue_creator/models/book_photo.dart';
import 'package:product_catalogue_creator/services/book_photo_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ImagePickerPhotoBytesPicker', () {
    test('reads selected bytes immediately and maps the source', () async {
      ImageSource? receivedSource;
      final picker = ImagePickerPhotoBytesPicker.withPicker((source) async {
        receivedSource = source;
        return XFile.fromData(
          Uint8List.fromList([1, 2, 3]),
          name: 'temporary.jpg',
          mimeType: 'image/jpeg',
        );
      });

      final bytes = await picker.pick(PhysicalPhotoSource.camera);

      expect(receivedSource, ImageSource.camera);
      expect(bytes, [1, 2, 3]);
    });

    test('returns null when the platform picker is cancelled', () async {
      final picker = ImagePickerPhotoBytesPicker.withPicker((_) async => null);

      expect(await picker.pick(PhysicalPhotoSource.gallery), isNull);
    });

    test('rejects a platform file before reading an oversized input', () async {
      final picker = ImagePickerPhotoBytesPicker.withPicker(
        (_) async => XFile.fromData(Uint8List.fromList([1, 2, 3])),
        maxInputBytes: 2,
      );

      await expectLater(
        picker.pick(PhysicalPhotoSource.gallery),
        throwsA(
          isA<BookPhotoException>().having(
            (error) => error.failure,
            'failure',
            BookPhotoFailure.inputTooLarge,
          ),
        ),
      );
    });
  });

  group('SafeBookPhotoProcessor', () {
    test('bakes orientation, resizes, and removes EXIF metadata', () async {
      final source = image_lib.Image(width: 2400, height: 1200)
        ..exif.imageIfd.orientation = 6
        ..exif.imageIfd.make = 'Private camera information';
      image_lib.fill(source, color: image_lib.ColorRgb8(50, 100, 150));
      final input = image_lib.encodeJpg(source, quality: 95);

      final output = await const SafeBookPhotoProcessor().process(input);
      final decoded = image_lib.decodeJpg(output);

      expect(decoded, isNotNull);
      expect(decoded!.width, 900);
      expect(decoded.height, 1800);
      expect(image_lib.decodeJpgExif(output), isNull);
      expect(output.take(2), [0xff, 0xd8]);
    });

    test('rejects compressed input larger than the configured limit', () async {
      final processor = SafeBookPhotoProcessor(maxInputBytes: 2);

      await expectLater(
        processor.process(Uint8List.fromList([1, 2, 3])),
        throwsA(_photoFailure(BookPhotoFailure.inputTooLarge)),
      );
    });

    test('rejects declared dimensions before decoding pixel data', () async {
      final input = image_lib.encodePng(image_lib.Image(width: 20, height: 20));
      final processor = SafeBookPhotoProcessor(maxSourcePixels: 399);

      await expectLater(
        processor.process(input),
        throwsA(_photoFailure(BookPhotoFailure.dimensionsTooLarge)),
      );
    });

    test('rejects formats outside ordinary camera and web photos', () async {
      final input = image_lib.encodeBmp(image_lib.Image(width: 2, height: 2));

      await expectLater(
        const SafeBookPhotoProcessor().process(input),
        throwsA(_photoFailure(BookPhotoFailure.unsupportedFormat)),
      );
    });

    test('enforces the configured processed output bound', () async {
      final input = image_lib.encodePng(image_lib.Image(width: 2, height: 2));
      final processor = SafeBookPhotoProcessor(maxOutputBytes: 1);

      await expectLater(
        processor.process(input),
        throwsA(_photoFailure(BookPhotoFailure.outputTooLarge)),
      );
    });
  });

  group('BookPhotoService', () {
    test(
      'creates a role-labelled physical-copy photo with stable values',
      () async {
        final picker = _FakePicker(Uint8List.fromList([1, 2, 3]));
        final processor = _FakeProcessor(Uint8List.fromList([9, 8, 7]));
        final service = BookPhotoService(
          picker: picker,
          processor: processor,
          createId: () => 'Photo/ID 001',
          now: () => DateTime.utc(2026, 8, 31, 12),
        );

        final photo = await service.acquire(
          bookId: 'Copy ID/ABC',
          sku: 'BOOK: Tallinn 42',
          role: BookPhotoRole.front,
          source: PhysicalPhotoSource.gallery,
          caption: '  Actual front cover  ',
        );

        expect(picker.lastSource, PhysicalPhotoSource.gallery);
        expect(processor.received, [1, 2, 3]);
        expect(photo, isNotNull);
        expect(photo!.id, 'Photo/ID 001');
        expect(photo.bookId, 'Copy ID/ABC');
        expect(photo.role, BookPhotoRole.front);
        expect(photo.mimeType, 'image/jpeg');
        expect(photo.bytes, [9, 8, 7]);
        expect(photo.caption, 'Actual front cover');
        expect(photo.createdAt, DateTime.utc(2026, 8, 31, 12));
        expect(
          photo.fileName,
          'book-tallinn-42-copy-id-abc-front-photo-id-001.jpg',
        );
        expect(photo.fileName, matches(RegExp(r'^[a-z0-9-]+\.jpg$')));
      },
    );

    test(
      'does not process or create a record when picking is cancelled',
      () async {
        final processor = _FakeProcessor(Uint8List.fromList([9]));
        final service = BookPhotoService(
          picker: _FakePicker(null),
          processor: processor,
          createId: () => 'unused',
        );

        final result = await service.acquire(
          bookId: 'copy-1',
          sku: 'BOOK-1',
          role: BookPhotoRole.spine,
          source: PhysicalPhotoSource.camera,
        );

        expect(result, isNull);
        expect(processor.received, isNull);
      },
    );
  });

  test(
    'portable filename includes copy and photo identity and is deterministic',
    () {
      final first = physicalBookPhotoFileName(
        sku: '../Ä Rare:Book?',
        bookId: r'C:\copies\42',
        role: BookPhotoRole.editionPage,
        photoId: '../../photo 7',
      );
      final second = physicalBookPhotoFileName(
        sku: '../Ä Rare:Book?',
        bookId: r'C:\copies\42',
        role: BookPhotoRole.editionPage,
        photoId: '../../photo 7',
      );

      expect(first, second);
      expect(first, contains('c-copies-42'));
      expect(first, contains('photo-7'));
      expect(first, contains('editionpage'));
      expect(first, matches(RegExp(r'^[a-z0-9-]+\.jpg$')));
      expect(first, isNot(contains('/')));
      expect(first, isNot(contains(r'\')));
    },
  );
}

Matcher _photoFailure(BookPhotoFailure failure) => isA<BookPhotoException>()
    .having((error) => error.failure, 'failure', failure);

class _FakePicker implements PhysicalPhotoBytesPicker {
  _FakePicker(this.bytes);

  final Uint8List? bytes;
  PhysicalPhotoSource? lastSource;

  @override
  Future<Uint8List?> pick(PhysicalPhotoSource source) async {
    lastSource = source;
    return bytes;
  }
}

class _FakeProcessor implements BookPhotoProcessor {
  _FakeProcessor(this.output);

  final Uint8List output;
  Uint8List? received;

  @override
  Future<Uint8List> process(Uint8List sourceBytes) async {
    received = sourceBytes;
    return output;
  }
}
