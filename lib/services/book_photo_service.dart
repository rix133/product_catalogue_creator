import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image_lib;
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../models/book_photo.dart';

/// Where a photo of the physical book should be acquired from.
enum PhysicalPhotoSource { camera, gallery }

enum BookPhotoFailure {
  inputTooLarge,
  unsupportedFormat,
  invalidImage,
  dimensionsTooLarge,
  outputTooLarge,
}

/// A user-facing, typed failure raised while preparing a physical-book photo.
class BookPhotoException implements Exception {
  const BookPhotoException(this.failure, this.message);

  final BookPhotoFailure failure;
  final String message;

  @override
  String toString() => message;
}

/// Acquires image bytes without exposing a temporary platform file path.
abstract interface class PhysicalPhotoBytesPicker {
  Future<Uint8List?> pick(PhysicalPhotoSource source);
}

typedef PickImageFile = Future<XFile?> Function(ImageSource source);

/// [image_picker] adapter that immediately copies a picked temporary file into
/// memory. The app must persist the returned processed bytes, never the path.
class ImagePickerPhotoBytesPicker implements PhysicalPhotoBytesPicker {
  ImagePickerPhotoBytesPicker({
    ImagePicker? imagePicker,
    this.maxInputBytes = SafeBookPhotoProcessor.defaultMaxInputBytes,
  }) : _pickImageFile = ((source) => (imagePicker ?? ImagePicker()).pickImage(
         source: source,
         maxWidth: 4000,
         maxHeight: 4000,
         imageQuality: 95,
         preferredCameraDevice: CameraDevice.rear,
         requestFullMetadata: false,
       ));

  @visibleForTesting
  const ImagePickerPhotoBytesPicker.withPicker(
    this._pickImageFile, {
    this.maxInputBytes = SafeBookPhotoProcessor.defaultMaxInputBytes,
  });

  final PickImageFile _pickImageFile;
  final int maxInputBytes;

  @override
  Future<Uint8List?> pick(PhysicalPhotoSource source) async {
    final file = await _pickImageFile(
      source == PhysicalPhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
    );
    if (file == null) return null;

    final length = await file.length();
    if (length > maxInputBytes) {
      throw const BookPhotoException(
        BookPhotoFailure.inputTooLarge,
        'That photo file is too large. Choose a smaller image.',
      );
    }

    // XFile paths can be temporary or absent on web. Read the data now.
    final bytes = await file.readAsBytes();
    if (bytes.length > maxInputBytes) {
      throw const BookPhotoException(
        BookPhotoFailure.inputTooLarge,
        'That photo file is too large. Choose a smaller image.',
      );
    }
    return Uint8List.fromList(bytes);
  }
}

/// Converts picked image bytes into a bounded, metadata-free JPEG.
abstract interface class BookPhotoProcessor {
  Future<Uint8List> process(Uint8List sourceBytes);
}

/// Defensively processes physical-copy photos on mobile and Flutter web.
///
/// Input byte length and declared dimensions are checked before decoding pixel
/// data. Only ordinary camera/photo formats are accepted. Re-encoding with an
/// empty EXIF block removes location and device metadata from the saved copy.
class SafeBookPhotoProcessor implements BookPhotoProcessor {
  const SafeBookPhotoProcessor({
    this.maxDimension = 1800,
    this.jpegQuality = 82,
    this.maxInputBytes = defaultMaxInputBytes,
    this.maxSourcePixels = 48000000,
    this.maxSourceDimension = 12000,
    this.maxOutputBytes = 8 * 1024 * 1024,
  });

  static const int defaultMaxInputBytes = 25 * 1024 * 1024;

  final int maxDimension;
  final int jpegQuality;
  final int maxInputBytes;
  final int maxSourcePixels;
  final int maxSourceDimension;
  final int maxOutputBytes;

  @override
  Future<Uint8List> process(Uint8List sourceBytes) => compute(
    _processBookPhoto,
    _PhotoProcessingRequest(
      bytes: sourceBytes,
      maxDimension: maxDimension,
      jpegQuality: jpegQuality,
      maxInputBytes: maxInputBytes,
      maxSourcePixels: maxSourcePixels,
      maxSourceDimension: maxSourceDimension,
      maxOutputBytes: maxOutputBytes,
    ),
  );
}

class _PhotoProcessingRequest {
  const _PhotoProcessingRequest({
    required this.bytes,
    required this.maxDimension,
    required this.jpegQuality,
    required this.maxInputBytes,
    required this.maxSourcePixels,
    required this.maxSourceDimension,
    required this.maxOutputBytes,
  });

  final Uint8List bytes;
  final int maxDimension;
  final int jpegQuality;
  final int maxInputBytes;
  final int maxSourcePixels;
  final int maxSourceDimension;
  final int maxOutputBytes;
}

Uint8List _processBookPhoto(_PhotoProcessingRequest request) {
  if (request.maxDimension < 1 ||
      request.jpegQuality < 1 ||
      request.jpegQuality > 100 ||
      request.maxInputBytes < 1 ||
      request.maxSourcePixels < 1 ||
      request.maxSourceDimension < 1 ||
      request.maxOutputBytes < 1) {
    throw ArgumentError('Photo processing limits must be positive and valid.');
  }
  if (request.bytes.isEmpty) {
    throw const BookPhotoException(
      BookPhotoFailure.invalidImage,
      'The selected file is empty.',
    );
  }
  if (request.bytes.length > request.maxInputBytes) {
    throw const BookPhotoException(
      BookPhotoFailure.inputTooLarge,
      'That photo file is too large. Choose a smaller image.',
    );
  }

  try {
    final decoder = image_lib.findDecoderForData(request.bytes);
    if (decoder == null ||
        !const {
          image_lib.ImageFormat.jpg,
          image_lib.ImageFormat.png,
          image_lib.ImageFormat.webp,
        }.contains(decoder.format)) {
      throw const BookPhotoException(
        BookPhotoFailure.unsupportedFormat,
        'Use a JPEG, PNG, or WebP photo.',
      );
    }

    final info = decoder.startDecode(request.bytes);
    if (info == null || info.width < 1 || info.height < 1) {
      throw const BookPhotoException(
        BookPhotoFailure.invalidImage,
        'The selected file is not a readable photo.',
      );
    }
    if (info.width > request.maxSourceDimension ||
        info.height > request.maxSourceDimension ||
        info.width > request.maxSourcePixels ~/ info.height) {
      throw const BookPhotoException(
        BookPhotoFailure.dimensionsTooLarge,
        'That photo has unusually large dimensions. Choose a smaller image.',
      );
    }

    final decoded = decoder.decodeFrame(0);
    if (decoded == null || !decoded.isValid) {
      throw const BookPhotoException(
        BookPhotoFailure.invalidImage,
        'The selected file is not a readable photo.',
      );
    }

    var prepared = image_lib.bakeOrientation(decoded);
    if (prepared.width > request.maxDimension ||
        prepared.height > request.maxDimension) {
      prepared = prepared.width >= prepared.height
          ? image_lib.copyResize(
              prepared,
              width: request.maxDimension,
              interpolation: image_lib.Interpolation.average,
            )
          : image_lib.copyResize(
              prepared,
              height: request.maxDimension,
              interpolation: image_lib.Interpolation.average,
            );
    }

    // The encoder otherwise preserves EXIF and ICC data from the source.
    prepared
      ..exif = image_lib.ExifData()
      ..iccProfile = null
      ..textData = null;
    final output = image_lib.encodeJpg(
      prepared,
      quality: request.jpegQuality,
      chroma: image_lib.JpegChroma.yuv420,
    );
    if (output.length > request.maxOutputBytes) {
      throw const BookPhotoException(
        BookPhotoFailure.outputTooLarge,
        'The processed photo is still too large. Choose a simpler image.',
      );
    }
    return output;
  } on BookPhotoException {
    rethrow;
  } on Object {
    throw const BookPhotoException(
      BookPhotoFailure.invalidImage,
      'The selected file is not a readable photo.',
    );
  }
}

typedef BookPhotoIdFactory = String Function();
typedef BookPhotoClock = DateTime Function();

abstract interface class BookPhotoAcquirer {
  Future<BookPhoto?> acquire({
    required String bookId,
    required String sku,
    required BookPhotoRole role,
    required PhysicalPhotoSource source,
    String caption = '',
  });
}

/// Coordinates acquisition and processing for one physical copy photograph.
class BookPhotoService implements BookPhotoAcquirer {
  BookPhotoService({
    PhysicalPhotoBytesPicker? picker,
    BookPhotoProcessor? processor,
    BookPhotoIdFactory? createId,
    BookPhotoClock? now,
  }) : _picker = picker ?? ImagePickerPhotoBytesPicker(),
       _processor = processor ?? const SafeBookPhotoProcessor(),
       _createId = createId ?? const Uuid().v4,
       _now = now ?? DateTime.now;

  final PhysicalPhotoBytesPicker _picker;
  final BookPhotoProcessor _processor;
  final BookPhotoIdFactory _createId;
  final BookPhotoClock _now;

  /// Returns `null` only when the user cancels the picker.
  @override
  Future<BookPhoto?> acquire({
    required String bookId,
    required String sku,
    required BookPhotoRole role,
    required PhysicalPhotoSource source,
    String caption = '',
  }) async {
    if (bookId.trim().isEmpty) {
      throw ArgumentError.value(bookId, 'bookId', 'must not be empty');
    }
    if (sku.trim().isEmpty) {
      throw ArgumentError.value(sku, 'sku', 'must not be empty');
    }

    final pickedBytes = await _picker.pick(source);
    if (pickedBytes == null) return null;

    final processedBytes = await _processor.process(pickedBytes);
    final id = _createId();
    if (id.trim().isEmpty) {
      throw StateError('The photo ID factory returned an empty ID.');
    }

    return BookPhoto(
      id: id,
      bookId: bookId,
      role: role,
      fileName: physicalBookPhotoFileName(
        sku: sku,
        bookId: bookId,
        role: role,
        photoId: id,
      ),
      mimeType: 'image/jpeg',
      bytes: processedBytes,
      createdAt: _now().toUtc(),
      caption: caption.trim(),
    );
  }
}

/// Builds a deterministic, portable filename with no path separators.
String physicalBookPhotoFileName({
  required String sku,
  required String bookId,
  required BookPhotoRole role,
  required String photoId,
}) {
  String safePart(String value, String fallback, int maxLength) {
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    final safe = normalized.isEmpty ? fallback : normalized;
    return safe.length <= maxLength ? safe : safe.substring(0, maxLength);
  }

  final safeSku = safePart(sku, 'book', 48);
  final safeBookId = safePart(bookId, 'copy', 40);
  final safeRole = safePart(role.name, 'other', 24);
  final safePhotoId = safePart(photoId, 'photo', 48);
  return '$safeSku-$safeBookId-$safeRole-$safePhotoId.jpg';
}
