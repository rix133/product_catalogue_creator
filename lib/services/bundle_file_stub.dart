import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' as files;

Future<files.XFile> createShareableExportFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async => files.XFile.fromData(bytes, name: fileName, mimeType: mimeType);
