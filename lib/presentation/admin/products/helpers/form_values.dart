/// Returns null when [value] is a usable http(s) image URL, otherwise a
/// message explaining what is wrong.
String? validateImageUrl(String value) {
  var text = value.trim();
  if (text.isEmpty) return 'Paste an image URL.';
  if (text.length > 2048) return 'This URL is too long.';
  if (text.contains(RegExp(r'\s'))) return 'URLs cannot contain spaces.';
  var uri = Uri.tryParse(text);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
    return 'Enter a full link starting with https:// (or http://).';
  }
  return null;
}

/// [value] trimmed, with its scheme in lower case ("Https://..." ->
/// "https://..."): the store only loads image links that start with a
/// lower-case "http", and a phone keyboard may capitalise the first letter.
/// For a URL that [validateImageUrl] accepted.
String normalizeImageUrl(String value) {
  var text = value.trim();
  // Uri always reports the scheme in lower case.
  var scheme = Uri.tryParse(text)?.scheme ?? '';
  if (scheme.isEmpty) return text;
  return '$scheme${text.substring(scheme.length)}';
}

/// Parses an amount typed by the admin. Empty text is 0; returns null when
/// the text is not a number. Whole amounts are returned as int so they are
/// stored (and shown in the store) without a trailing ".0".
num? parseAmount(String text) {
  var trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  var value = num.tryParse(trimmed);
  if (value == null || !value.isFinite) return null;
  if (value is double && value == value.truncateToDouble()) return value.toInt();
  return value;
}

/// Adds [hint] (e.g. "You can still add images by URL.") to an upload error,
/// unless the message already mentions URLs or the session has expired (the
/// admin must sign in again either way).
String withUrlFallbackHint(String error, String hint) {
  var lower = error.toLowerCase();
  if (lower.contains('url') || lower.contains('session')) return error;
  var trimmed = error.trim();
  var separator = trimmed.endsWith('.') || trimmed.endsWith('!') ? ' ' : '. ';
  return '$trimmed$separator$hint';
}

/// Text for an amount field: "499" or "499.5".
String formatAmountInput(num value) {
  if (value == 0) return '';
  if (value is int || value == value.truncateToDouble()) return value.toInt().toString();
  return value.toString();
}
