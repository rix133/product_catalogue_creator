import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' as files;
import 'package:path_provider/path_provider.dart';

/// Writes a temporary export file on mobile/desktop so Android/iOS share
/// targets receive a concrete file path with the exact filename and MIME type.
Future<files.XFile> createShareableExportFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final tempDir = await getTemporaryDirectory();
  final exportDir = Directory(
    '${tempDir.path}${Platform.pathSeparator}exports',
  );
  if (!await exportDir.exists()) {
    await exportDir.create(recursive: true);
  }
  final file = File('${exportDir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return files.XFile(file.path, name: fileName, mimeType: mimeType);
}
