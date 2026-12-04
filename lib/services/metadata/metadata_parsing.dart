Map<String, dynamic>? stringKeyedMap(Object? value) {
  if (value is! Map) {
    return null;
  }
  return value.map<String, dynamic>(
    (key, dynamic entryValue) => MapEntry(key.toString(), entryValue),
  );
}

List<Object?> objectList(Object? value) {
  if (value is! List) {
    return const <Object?>[];
  }
  return List<Object?>.from(value);
}

String? nonEmptyString(Object? value) {
  if (value is! String) {
    return null;
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Uri? safeHttpUri(Object? value) {
  final text = nonEmptyString(value);
  if (text == null) {
    return null;
  }
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  return uri.scheme == 'http' ? uri.replace(scheme: 'https') : uri;
}
