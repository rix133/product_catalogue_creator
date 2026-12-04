import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import '../models/book_copy.dart';
import '../models/book_photo.dart';

/// A validation failure that leaves the current catalogue untouched.
class CatalogueBundleException implements Exception {
  const CatalogueBundleException(this.message);

  final String message;

  @override
  String toString() => 'CatalogueBundleException: $message';
}

/// Validated data ready for a caller-controlled merge by immutable copy ID.
class CatalogueBundleContents {
  CatalogueBundleContents({
    required Map<String, BookCopy> copiesById,
    required Map<String, List<BookPhoto>> photosByCopyId,
    required this.manifest,
  }) : copiesById = Map.unmodifiable(copiesById),
       photosByCopyId = Map<String, List<BookPhoto>>.unmodifiable(
         photosByCopyId.map<String, List<BookPhoto>>(
           (copyId, photos) =>
               MapEntry(copyId, List<BookPhoto>.unmodifiable(photos)),
         ),
       );

  final Map<String, BookCopy> copiesById;
  final Map<String, List<BookPhoto>> photosByCopyId;
  final Map<String, Object?> manifest;
}

/// Creates and validates the local phone-to-web catalogue transfer format.
///
/// No files are written during import. The caller receives a fully validated,
/// staged result and decides how to resolve revisions for each physical copy.
class CatalogueBundleService {
  const CatalogueBundleService({
    this.maxBundleBytes = 250 * 1024 * 1024,
    this.maxEntries = 5000,
    this.maxEntryBytes = 25 * 1024 * 1024,
    this.maxUncompressedBytes = 500 * 1024 * 1024,
  });

  static const format = 'book-catalogue';
  static const schemaVersion = 1;
  static const manifestPath = 'manifest.json';
  static const cataloguePath = 'catalogue.json';

  final int maxBundleBytes;
  final int maxEntries;
  final int maxEntryBytes;
  final int maxUncompressedBytes;

  Uint8List exportBundle({
    required List<BookCopy> copies,
    required List<BookPhoto> photos,
    required DateTime createdAt,
    String catalogueId = 'local-catalogue',
    String? bundleId,
  }) {
    if (catalogueId.trim().isEmpty) {
      throw const CatalogueBundleException('Catalogue ID cannot be empty.');
    }

    final sortedCopies = [...copies]..sort((a, b) => a.id.compareTo(b.id));
    final copiesById = <String, BookCopy>{};
    for (final copy in sortedCopies) {
      _requireSafeId(copy.id, label: 'copy ID');
      if (copiesById.containsKey(copy.id)) {
        throw CatalogueBundleException('Duplicate copy ID: ${copy.id}.');
      }
      copiesById[copy.id] = copy;
    }

    final photosByCopyId = <String, List<BookPhoto>>{};
    final photoIds = <String>{};
    for (final photo in photos) {
      _requireSafeId(photo.id, label: 'photo ID');
      if (!copiesById.containsKey(photo.bookId)) {
        throw CatalogueBundleException(
          'Photo ${photo.id} belongs to missing copy ${photo.bookId}.',
        );
      }
      if (!photoIds.add(photo.id)) {
        throw CatalogueBundleException('Duplicate photo ID: ${photo.id}.');
      }
      _extensionForMime(photo.mimeType);
      _validateImageBytes(photo.bytes, photo.mimeType, photo.id);
      photosByCopyId.putIfAbsent(photo.bookId, () => []).add(photo);
    }

    for (final copyPhotos in photosByCopyId.values) {
      copyPhotos.sort(_comparePhotos);
    }

    final archivePayloads = <String, _BundlePayload>{};
    final catalogueCopies = <Map<String, Object?>>[];
    for (final copy in sortedCopies) {
      final photoJson = <Map<String, Object?>>[];
      for (final photo in photosByCopyId[copy.id] ?? const <BookPhoto>[]) {
        final extension = _extensionForMime(photo.mimeType);
        final path = 'photos/${copy.id}/${photo.id}.$extension';
        _addPayload(
          archivePayloads,
          path,
          photo.bytes,
          kind: 'physical_photo',
          mediaType: photo.mimeType,
        );
        photoJson.add(photo.toJson(bundlePath: path));
      }
      catalogueCopies.add({'book': copy.toJson(), 'photos': photoJson});
    }

    final catalogueBytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schema_version': schemaVersion,
          'copies': catalogueCopies,
        }),
      ),
    );
    _addPayload(
      archivePayloads,
      cataloguePath,
      catalogueBytes,
      kind: 'catalogue',
      mediaType: 'application/json',
    );

    final orderedPayloads = archivePayloads.values.toList()
      ..sort((a, b) {
        if (a.path == cataloguePath) return -1;
        if (b.path == cataloguePath) return 1;
        return a.path.compareTo(b.path);
      });
    final timestamp = createdAt.toUtc();
    final effectiveBundleId =
        bundleId ?? 'catalogue-${timestamp.microsecondsSinceEpoch}';
    if (effectiveBundleId.trim().isEmpty) {
      throw const CatalogueBundleException('Bundle ID cannot be empty.');
    }
    final manifest = <String, Object?>{
      'format': format,
      'schema_version': schemaVersion,
      'bundle_id': effectiveBundleId,
      'created_at': timestamp.toIso8601String(),
      'generator': const {
        'name': 'Product Catalogue Creator',
        'format_version': schemaVersion,
      },
      'scope': 'complete',
      'catalogue_id': catalogueId,
      'record_count': sortedCopies.length,
      'files': orderedPayloads.map((payload) => payload.manifestJson).toList(),
    };

    final manifestBytes = utf8.encode(jsonEncode(manifest));
    final allEntrySizes = <int>[
      manifestBytes.length,
      ...orderedPayloads.map((payload) => payload.bytes.length),
    ];
    if (allEntrySizes.length > maxEntries) {
      throw CatalogueBundleException(
        'Bundle contains more than $maxEntries entries.',
      );
    }
    if (allEntrySizes.any((size) => size > maxEntryBytes)) {
      throw CatalogueBundleException(
        'A bundle file exceeds the ${_mebibytes(maxEntryBytes)} MiB entry limit.',
      );
    }
    final totalUncompressedSize = allEntrySizes.fold<int>(
      0,
      (total, size) => total + size,
    );
    if (totalUncompressedSize > maxUncompressedBytes) {
      throw CatalogueBundleException(
        'Bundle exceeds the ${_mebibytes(maxUncompressedBytes)} MiB '
        'uncompressed limit.',
      );
    }

    final archive = Archive()
      ..addFile(ArchiveFile.bytes(manifestPath, manifestBytes));
    for (final payload in orderedPayloads) {
      archive.addFile(ArchiveFile.bytes(payload.path, payload.bytes));
    }

    final encoded = ZipEncoder().encodeBytes(archive, modified: timestamp);
    if (encoded.length > maxBundleBytes) {
      throw CatalogueBundleException(
        'Bundle exceeds the ${_mebibytes(maxBundleBytes)} MiB size limit.',
      );
    }
    return encoded;
  }

  CatalogueBundleContents importBundle(Uint8List bundleBytes) {
    if (bundleBytes.length > maxBundleBytes) {
      throw CatalogueBundleException(
        'Bundle exceeds the ${_mebibytes(maxBundleBytes)} MiB size limit.',
      );
    }

    late final ZipDecoder decoder;
    late final Archive archive;
    try {
      decoder = ZipDecoder();
      archive = decoder.decodeBytes(bundleBytes);
    } on Object catch (error) {
      throw CatalogueBundleException('The ZIP file cannot be read: $error');
    }

    final headers = decoder.directory.fileHeaders;
    if (headers.length > maxEntries) {
      throw CatalogueBundleException(
        'Archive contains more than $maxEntries entries.',
      );
    }
    final headerNames = <String>{};
    final lowerHeaderNames = <String>{};
    var totalSize = 0;
    for (final header in headers) {
      final name = header.filename;
      _validateArchivePath(name, isDirectory: _headerIsDirectory(name));
      if (!headerNames.add(name) || !lowerHeaderNames.add(name.toLowerCase())) {
        throw CatalogueBundleException('Duplicate archive path: $name.');
      }
      if ((header.generalPurposeBitFlag & 1) != 0) {
        throw CatalogueBundleException(
          'Encrypted archive entries are not supported.',
        );
      }
      if (_headerIsSymbolicLink(
        header.versionMadeBy,
        header.externalFileAttributes,
      )) {
        throw CatalogueBundleException(
          'Symbolic links are not allowed: $name.',
        );
      }
      if (!_headerIsDirectory(name)) {
        if (header.uncompressedSize > maxEntryBytes) {
          throw CatalogueBundleException(
            '$name exceeds the ${_mebibytes(maxEntryBytes)} MiB entry limit.',
          );
        }
        totalSize += header.uncompressedSize;
        if (totalSize > maxUncompressedBytes) {
          throw CatalogueBundleException(
            'Archive exceeds the ${_mebibytes(maxUncompressedBytes)} MiB '
            'uncompressed limit.',
          );
        }
      }
    }

    for (final entry in archive) {
      if (entry.isSymbolicLink) {
        throw CatalogueBundleException(
          'Symbolic links are not allowed: ${entry.name}.',
        );
      }
    }

    final entriesByPath = <String, ArchiveFile>{
      for (final entry in archive.where((entry) => entry.isFile))
        entry.name: entry,
    };
    final manifestEntry = entriesByPath[manifestPath];
    if (manifestEntry == null) {
      throw const CatalogueBundleException('manifest.json is missing.');
    }
    final manifest = _decodeJsonObject(
      _readEntry(manifestEntry),
      label: manifestPath,
    );
    if (manifest['format'] != format) {
      throw const CatalogueBundleException('Unsupported bundle format.');
    }
    if (manifest['schema_version'] != schemaVersion) {
      throw CatalogueBundleException(
        'Unsupported schema version: ${manifest['schema_version']}.',
      );
    }
    if (manifest['bundle_id']?.toString().trim().isEmpty ?? true) {
      throw const CatalogueBundleException('Manifest bundle ID is missing.');
    }

    final rawFiles = manifest['files'];
    if (rawFiles is! List<Object?>) {
      throw const CatalogueBundleException('Manifest files must be a list.');
    }
    final declaredByPath = <String, _DeclaredBundleFile>{};
    final lowerDeclaredPaths = <String>{};
    for (final rawFile in rawFiles) {
      if (rawFile is! Map<Object?, Object?>) {
        throw const CatalogueBundleException(
          'Manifest contains an invalid file entry.',
        );
      }
      final declaration = _DeclaredBundleFile.fromJson(rawFile);
      _validateArchivePath(declaration.path);
      if (declaration.path == manifestPath ||
          declaredByPath.containsKey(declaration.path) ||
          !lowerDeclaredPaths.add(declaration.path.toLowerCase())) {
        throw CatalogueBundleException(
          'Duplicate or reserved manifest path: ${declaration.path}.',
        );
      }
      declaredByPath[declaration.path] = declaration;
    }
    final catalogueDeclaration = declaredByPath[cataloguePath];
    if (catalogueDeclaration == null ||
        catalogueDeclaration.kind != 'catalogue' ||
        catalogueDeclaration.mediaType != 'application/json') {
      throw const CatalogueBundleException(
        'catalogue.json must be declared as the catalogue JSON file.',
      );
    }
    for (final declaration in declaredByPath.values) {
      if (declaration.path != cataloguePath &&
          declaration.kind != 'physical_photo') {
        throw CatalogueBundleException(
          'Unsupported manifest file kind at ${declaration.path}.',
        );
      }
    }

    final allowedFiles = {manifestPath, ...declaredByPath.keys};
    for (final path in entriesByPath.keys) {
      if (!allowedFiles.contains(path)) {
        throw CatalogueBundleException('Unrecognized archive file: $path.');
      }
    }
    for (final declaration in declaredByPath.values) {
      final entry = entriesByPath[declaration.path];
      if (entry == null) {
        throw CatalogueBundleException(
          'Declared file is missing: ${declaration.path}.',
        );
      }
      final bytes = _readEntry(entry);
      if (bytes.length != declaration.size) {
        throw CatalogueBundleException(
          'Size mismatch for ${declaration.path}.',
        );
      }
      final digest = sha256.convert(bytes).toString();
      if (digest != declaration.sha256Digest.toLowerCase()) {
        throw CatalogueBundleException(
          'SHA-256 mismatch for ${declaration.path}.',
        );
      }
    }

    final catalogue = _decodeJsonObject(
      _readEntry(entriesByPath[cataloguePath]!),
      label: cataloguePath,
    );
    if (catalogue['schema_version'] != schemaVersion) {
      throw CatalogueBundleException(
        'Unsupported catalogue schema version: ${catalogue['schema_version']}.',
      );
    }
    final rawCopies = catalogue['copies'];
    if (rawCopies is! List<Object?>) {
      throw const CatalogueBundleException('Catalogue copies must be a list.');
    }

    final copiesById = <String, BookCopy>{};
    final photosByCopyId = <String, List<BookPhoto>>{};
    final referencedPhotoPaths = <String>{};
    final seenPhotoIds = <String>{};
    for (var index = 0; index < rawCopies.length; index++) {
      final rawCopy = rawCopies[index];
      if (rawCopy is! Map<Object?, Object?>) {
        throw CatalogueBundleException('Copy $index is not an object.');
      }
      final rawBook = rawCopy['book'];
      if (rawBook is! Map<Object?, Object?>) {
        throw CatalogueBundleException('Copy $index has no book object.');
      }
      late final BookCopy copy;
      try {
        copy = BookCopy.fromJson(Map<String, Object?>.from(rawBook));
      } on Object catch (error) {
        throw CatalogueBundleException('Copy $index is invalid: $error');
      }
      _requireSafeId(copy.id, label: 'copy ID');
      if (copiesById.containsKey(copy.id)) {
        throw CatalogueBundleException('Duplicate copy ID: ${copy.id}.');
      }
      copiesById[copy.id] = copy;

      final rawPhotos = rawCopy['photos'];
      if (rawPhotos is! List<Object?>) {
        throw CatalogueBundleException(
          'Photos for copy ${copy.id} must be a list.',
        );
      }
      final importedPhotos = <BookPhoto>[];
      for (final rawPhoto in rawPhotos) {
        if (rawPhoto is! Map<Object?, Object?>) {
          throw CatalogueBundleException(
            'Copy ${copy.id} contains invalid photo metadata.',
          );
        }
        final photoJson = Map<String, Object?>.from(rawPhoto);
        final photoId = _requiredText(photoJson, 'id', label: 'photo ID');
        final bookId = _requiredText(
          photoJson,
          'book_id',
          label: 'photo book ID',
        );
        final path = _requiredText(photoJson, 'path', label: 'photo path');
        final mimeType = _requiredText(
          photoJson,
          'mime_type',
          label: 'photo MIME type',
        );
        final fileName = _requiredText(
          photoJson,
          'file_name',
          label: 'photo filename',
        );
        _requireSafeId(photoId, label: 'photo ID');
        if (bookId != copy.id) {
          throw CatalogueBundleException(
            'Photo $photoId is attached to the wrong copy.',
          );
        }
        if (!_isSafeOriginalFileName(fileName)) {
          throw CatalogueBundleException(
            'Photo $photoId has an unsafe filename.',
          );
        }
        final extension = _extensionForMime(mimeType);
        final expectedPath = 'photos/${copy.id}/$photoId.$extension';
        if (path != expectedPath || !referencedPhotoPaths.add(path)) {
          throw CatalogueBundleException(
            'Photo $photoId has an invalid or duplicate bundle path.',
          );
        }
        if (!seenPhotoIds.add(photoId)) {
          throw CatalogueBundleException('Duplicate photo ID: $photoId.');
        }
        final declaration = declaredByPath[path];
        if (declaration == null ||
            declaration.kind != 'physical_photo' ||
            declaration.mediaType != mimeType) {
          throw CatalogueBundleException(
            'Photo $photoId does not match its manifest declaration.',
          );
        }
        final bytes = _readEntry(entriesByPath[path]!);
        _validateImageBytes(bytes, mimeType, photoId);
        final createdAt = DateTime.tryParse(
          _requiredText(photoJson, 'created_at', label: 'photo creation time'),
        );
        if (createdAt == null) {
          throw CatalogueBundleException(
            'Photo $photoId has an invalid creation time.',
          );
        }
        importedPhotos.add(
          BookPhoto(
            id: photoId,
            bookId: bookId,
            role: BookPhoto.roleFromName(photoJson['role']?.toString()),
            fileName: fileName,
            mimeType: mimeType,
            bytes: bytes,
            createdAt: createdAt,
            caption: photoJson['caption']?.toString() ?? '',
          ),
        );
      }
      importedPhotos.sort(_comparePhotos);
      photosByCopyId[copy.id] = importedPhotos;
    }

    final declaredPhotoPaths = declaredByPath.values
        .where((file) => file.kind == 'physical_photo')
        .map((file) => file.path)
        .toSet();
    if (declaredPhotoPaths.length != referencedPhotoPaths.length ||
        !declaredPhotoPaths.containsAll(referencedPhotoPaths)) {
      throw const CatalogueBundleException(
        'Manifest contains unreferenced physical photo files.',
      );
    }
    if (manifest['record_count'] != copiesById.length) {
      throw const CatalogueBundleException(
        'Manifest record count does not match catalogue data.',
      );
    }

    return CatalogueBundleContents(
      copiesById: copiesById,
      photosByCopyId: photosByCopyId,
      manifest: Map.unmodifiable(manifest),
    );
  }

  static void _addPayload(
    Map<String, _BundlePayload> payloads,
    String path,
    List<int> bytes, {
    required String kind,
    required String mediaType,
  }) {
    _validateArchivePath(path);
    if (payloads.containsKey(path)) {
      throw CatalogueBundleException('Duplicate output path: $path.');
    }
    payloads[path] = _BundlePayload(
      path: path,
      bytes: Uint8List.fromList(bytes),
      kind: kind,
      mediaType: mediaType,
    );
  }

  static Uint8List _readEntry(ArchiveFile entry) {
    try {
      return entry.readBytes() ?? Uint8List(0);
    } on Object catch (error) {
      throw CatalogueBundleException('Cannot read ${entry.name}: $error');
    }
  }

  static Map<String, Object?> _decodeJsonObject(
    List<int> bytes, {
    required String label,
  }) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (decoded is! Map<Object?, Object?>) {
        throw const FormatException('root value is not an object');
      }
      return Map<String, Object?>.from(decoded);
    } on Object catch (error) {
      throw CatalogueBundleException('$label is invalid JSON: $error');
    }
  }

  static String _requiredText(
    Map<String, Object?> json,
    String key, {
    required String label,
  }) {
    final value = json[key]?.toString() ?? '';
    if (value.trim().isEmpty) {
      throw CatalogueBundleException('$label is missing.');
    }
    return value;
  }

  static void _validateArchivePath(String path, {bool isDirectory = false}) {
    if (path.isEmpty || path.length > 240) {
      throw CatalogueBundleException('Unsafe archive path: $path.');
    }
    if (path.contains('\\') ||
        path.startsWith('/') ||
        RegExp(r'^[A-Za-z]:').hasMatch(path) ||
        path.codeUnits.any((code) => code < 32 || code == 127)) {
      throw CatalogueBundleException('Unsafe archive path: $path.');
    }
    final checkedPath = isDirectory && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    final parts = checkedPath.split('/');
    if (checkedPath.isEmpty ||
        parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw CatalogueBundleException('Unsafe archive path: $path.');
    }
  }

  static void _requireSafeId(String id, {required String label}) {
    if (id.isEmpty ||
        id.length > 80 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw CatalogueBundleException('Unsafe $label: $id.');
    }
  }

  static bool _isSafeOriginalFileName(String fileName) =>
      fileName.isNotEmpty &&
      fileName.length <= 255 &&
      !fileName.contains('/') &&
      !fileName.contains('\\') &&
      !fileName.codeUnits.any((code) => code < 32 || code == 127);

  static bool _headerIsDirectory(String name) => name.endsWith('/');

  static bool _headerIsSymbolicLink(int versionMadeBy, int attributes) {
    final madeByUnix = versionMadeBy >> 8 == 3;
    final fileType = (attributes >> 16) & 0xf000;
    return madeByUnix && fileType == 0xa000;
  }

  static String _extensionForMime(String mimeType) => switch (mimeType) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => throw CatalogueBundleException(
      'Unsupported physical photo MIME type: $mimeType.',
    ),
  };

  static void _validateImageBytes(
    List<int> bytes,
    String mimeType,
    String photoId,
  ) {
    final valid = switch (mimeType) {
      'image/jpeg' =>
        bytes.length >= 3 &&
            bytes[0] == 0xff &&
            bytes[1] == 0xd8 &&
            bytes[2] == 0xff,
      'image/png' =>
        bytes.length >= 8 &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4e &&
            bytes[3] == 0x47 &&
            bytes[4] == 0x0d &&
            bytes[5] == 0x0a &&
            bytes[6] == 0x1a &&
            bytes[7] == 0x0a,
      'image/webp' =>
        bytes.length >= 12 &&
            ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
            ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP',
      _ => false,
    };
    if (!valid) {
      throw CatalogueBundleException(
        'Photo $photoId does not contain valid $mimeType data.',
      );
    }
  }

  static int _comparePhotos(BookPhoto a, BookPhoto b) {
    final role = a.role.index.compareTo(b.role.index);
    if (role != 0) return role;
    final created = a.createdAt.compareTo(b.createdAt);
    if (created != 0) return created;
    return a.id.compareTo(b.id);
  }

  static int _mebibytes(int bytes) => bytes ~/ (1024 * 1024);
}

class _BundlePayload {
  _BundlePayload({
    required this.path,
    required this.bytes,
    required this.kind,
    required this.mediaType,
  });

  final String path;
  final Uint8List bytes;
  final String kind;
  final String mediaType;

  Map<String, Object?> get manifestJson => {
    'path': path,
    'kind': kind,
    'media_type': mediaType,
    'size': bytes.length,
    'sha256': sha256.convert(bytes).toString(),
  };
}

class _DeclaredBundleFile {
  const _DeclaredBundleFile({
    required this.path,
    required this.kind,
    required this.mediaType,
    required this.size,
    required this.sha256Digest,
  });

  final String path;
  final String kind;
  final String mediaType;
  final int size;
  final String sha256Digest;

  factory _DeclaredBundleFile.fromJson(Map<Object?, Object?> json) {
    String requiredText(String key) {
      final value = json[key]?.toString() ?? '';
      if (value.trim().isEmpty) {
        throw CatalogueBundleException('Manifest file $key is missing.');
      }
      return value;
    }

    final rawSize = json['size'];
    if (rawSize is! num || rawSize < 0 || rawSize.toInt() != rawSize) {
      throw const CatalogueBundleException('Manifest file size is invalid.');
    }
    final digest = requiredText('sha256');
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(digest)) {
      throw const CatalogueBundleException('Manifest SHA-256 is invalid.');
    }
    return _DeclaredBundleFile(
      path: requiredText('path'),
      kind: requiredText('kind'),
      mediaType: requiredText('media_type'),
      size: rawSize.toInt(),
      sha256Digest: digest,
    );
  }
}
