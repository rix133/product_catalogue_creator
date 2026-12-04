import 'dart:typed_data';

enum BookPhotoRole {
  front('Front cover'),
  back('Back cover'),
  spine('Spine'),
  editionPage('Edition / copyright page'),
  titlePage('Title page'),
  dustJacket('Dust jacket'),
  condition('Condition detail'),
  other('Other');

  const BookPhotoRole(this.label);

  final String label;
}

/// A photograph of the physical copy, never a third-party reference cover.
class BookPhoto {
  BookPhoto({
    required this.id,
    required this.bookId,
    required this.role,
    required this.fileName,
    required this.mimeType,
    required Uint8List bytes,
    required this.createdAt,
    this.caption = '',
  }) : _bytes = Uint8List.fromList(bytes);

  final String id;
  final String bookId;
  final BookPhotoRole role;
  final String fileName;
  final String mimeType;
  final Uint8List _bytes;
  Uint8List get bytes => Uint8List.fromList(_bytes);
  final DateTime createdAt;
  final String caption;

  BookPhoto copyWith({BookPhotoRole? role, String? caption}) => BookPhoto(
    id: id,
    bookId: bookId,
    role: role ?? this.role,
    fileName: fileName,
    mimeType: mimeType,
    bytes: _bytes,
    createdAt: createdAt,
    caption: caption ?? this.caption,
  );

  Map<String, Object?> toJson({required String bundlePath}) => {
    'id': id,
    'book_id': bookId,
    'role': role.name,
    'file_name': fileName,
    'mime_type': mimeType,
    'path': bundlePath,
    'caption': caption,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  static BookPhotoRole roleFromName(String? value) =>
      BookPhotoRole.values.where((role) => role.name == value).firstOrNull ??
      BookPhotoRole.other;
}
