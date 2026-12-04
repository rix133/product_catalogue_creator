import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<List<Map<String, Object?>>> readLegacyCatalogue() async {
  final directory = await getApplicationDocumentsDirectory();
  final file = File('${directory.path}${Platform.pathSeparator}books.json');
  if (!await file.exists()) return const [];

  final decoded = jsonDecode(await file.readAsString());
  if (decoded is! List<Object?>) {
    throw const FormatException('Legacy books.json must contain a list.');
  }

  return decoded
      .map((value) {
        if (value is! Map<Object?, Object?>) {
          throw const FormatException('A legacy book row is not an object.');
        }
        return value.map((key, item) => MapEntry(key.toString(), item));
      })
      .toList(growable: false);
}
