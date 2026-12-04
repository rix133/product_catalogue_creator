import 'dart:ui';

import 'package:file_selector/file_selector.dart' as files;
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart' as share;

import 'bundle_file_stub.dart' if (dart.library.io) 'bundle_file_io.dart';

class BundleFileException implements Exception {
  const BundleFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Bridges in-memory validated exports (ZIP bundles and CSV spreadsheets) to
/// browser/desktop downloads and mobile share sheets without importing
/// `dart:io` into the web build.
class BundleFileService {
  const BundleFileService();

  static const _zipTypes = <files.XTypeGroup>[
    files.XTypeGroup(
      label: 'ZIP archive',
      extensions: <String>['zip'],
      mimeTypes: <String>['application/zip', 'application/x-zip-compressed'],
      uniformTypeIdentifiers: <String>['public.zip-archive'],
    ),
  ];

  static const _csvTypes = <files.XTypeGroup>[
    files.XTypeGroup(
      label: 'CSV spreadsheet',
      extensions: <String>['csv'],
      mimeTypes: <String>['text/csv', 'text/comma-separated-values'],
      uniformTypeIdentifiers: <String>['public.comma-separated-values-text'],
    ),
  ];

  Future<bool> saveZip({
    required Uint8List bytes,
    required String suggestedName,
    Rect? sharePositionOrigin,
  }) => _saveFile(
    bytes: bytes,
    safeName: _safeFileName(suggestedName, extension: 'zip'),
    mimeType: 'application/zip',
    typeGroups: _zipTypes,
    shareText: 'Book Catalogue 2 export',
    sharePositionOrigin: sharePositionOrigin,
  );

  Future<bool> saveCsv({
    required Uint8List bytes,
    required String suggestedName,
    Rect? sharePositionOrigin,
  }) => _saveFile(
    bytes: bytes,
    safeName: _safeFileName(suggestedName, extension: 'csv'),
    mimeType: 'text/csv',
    typeGroups: _csvTypes,
    shareText: 'Book Catalogue 2 spreadsheet for computer viewing',
    sharePositionOrigin: sharePositionOrigin,
  );

  Future<bool> _saveFile({
    required Uint8List bytes,
    required String safeName,
    required String mimeType,
    required List<files.XTypeGroup> typeGroups,
    required String shareText,
    Rect? sharePositionOrigin,
  }) async {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      final shareFile = await createShareableExportFile(
        bytes: bytes,
        fileName: safeName,
        mimeType: mimeType,
      );
      final result = await share.SharePlus.instance.share(
        share.ShareParams(
          files: [shareFile],
          fileNameOverrides: [safeName],
          subject: safeName,
          text: shareText,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      return result.status != share.ShareResultStatus.dismissed;
    }

    final xFile = files.XFile.fromData(
      bytes,
      name: safeName,
      mimeType: mimeType,
    );
    final destination = await files.getSaveLocation(
      suggestedName: safeName,
      acceptedTypeGroups: typeGroups,
    );
    if (destination == null) return false;
    await xFile.saveTo(destination.path);
    return true;
  }

  Future<Uint8List?> chooseZip({int maxBytes = 250 * 1024 * 1024}) async {
    final selected = await files.openFile(acceptedTypeGroups: _zipTypes);
    if (selected == null) return null;
    final length = await selected.length();
    if (length > maxBytes) {
      throw BundleFileException(
        'The selected ZIP is larger than ${maxBytes ~/ (1024 * 1024)} MiB.',
      );
    }
    final bytes = await selected.readAsBytes();
    if (bytes.length > maxBytes) {
      throw BundleFileException(
        'The selected ZIP is larger than ${maxBytes ~/ (1024 * 1024)} MiB.',
      );
    }
    return Uint8List.fromList(bytes);
  }

  static String _safeFileName(String value, {required String extension}) {
    final base = value
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-');
    final nonEmptyBase = base.isEmpty ? 'book-catalogue' : base;
    final suffix = '.$extension';
    return nonEmptyBase.toLowerCase().endsWith(suffix)
        ? nonEmptyBase
        : '$nonEmptyBase$suffix';
  }
}
