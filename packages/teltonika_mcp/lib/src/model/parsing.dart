/// Helpers for defensively parsing RutOS JSON payloads.
///
/// RutOS responses vary by firmware and many endpoints in the design are still
/// **(verify)**, so these helpers look a value up under any of several candidate
/// keys and coerce loosely-typed JSON (numbers-as-strings, 0/1 booleans) into
/// Dart types. They return null rather than throwing when a key is absent.
library;

/// Returns the first non-null value among [keys], or null.
Object? pickRaw(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value != null) return value;
  }
  return null;
}

/// Reads a string (stringifying non-string scalars) from the first present key.
String? pickString(Map<String, dynamic> json, List<String> keys) {
  final value = pickRaw(json, keys);
  if (value == null) return null;
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}

/// Reads a number (parsing numeric strings) from the first present key.
num? pickNum(Map<String, dynamic> json, List<String> keys) {
  final value = pickRaw(json, keys);
  if (value is num) return value;
  if (value is String) return num.tryParse(value.trim());
  return null;
}

/// Reads an integer from the first present key.
int? pickInt(Map<String, dynamic> json, List<String> keys) =>
    pickNum(json, keys)?.toInt();

/// Reads a boolean (accepting 0/1 and common string spellings).
bool? pickBool(Map<String, dynamic> json, List<String> keys) {
  final value = pickRaw(json, keys);
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    switch (value.toLowerCase()) {
      case '1':
      case 'true':
      case 'yes':
      case 'on':
      case 'enabled':
        return true;
      case '0':
      case 'false':
      case 'no':
      case 'off':
      case 'disabled':
        return false;
    }
  }
  return null;
}
