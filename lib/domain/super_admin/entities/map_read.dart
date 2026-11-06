/// Tolerant readers for Firestore maps (missing or wrongly typed fields fall
/// back to defaults), so one odd document never breaks a list.
String readString(Map<String, dynamic> map, String key, [String fallback = '']) {
  var value = map[key];
  return value is String ? value : fallback;
}

num readNum(Map<String, dynamic> map, String key, [num fallback = 0]) {
  var value = map[key];
  return value is num ? value : fallback;
}

num ? readNumOrNull(Map<String, dynamic> map, String key) {
  var value = map[key];
  return value is num ? value : null;
}

bool readBool(Map<String, dynamic> map, String key, [bool fallback = false]) {
  var value = map[key];
  return value is bool ? value : fallback;
}

Map<String, dynamic> readMap(Map<String, dynamic> map, String key) {
  var value = map[key];
  if (value is Map) return Map<String, dynamic>.from(value);
  return const {};
}

/// A Firestore `Timestamp` (anything with `toDate()`), a `DateTime`, or null.
DateTime ? readDate(Map<String, dynamic> map, String key) {
  var value = map[key];
  if (value == null) return null;
  if (value is DateTime) return value;
  try {
    var date = (value as dynamic).toDate();
    return date is DateTime ? date : null;
  } catch (_) {
    return null;
  }
}
