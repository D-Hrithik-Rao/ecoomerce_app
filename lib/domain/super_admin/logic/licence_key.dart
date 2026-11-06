import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Admin licence keys (MULTI_BUSINESS_SPEC.md §0 and §0.1).
///
/// A key is 16 characters from [alphabet] (no 0/O, 1/I look-alikes), shown in
/// groups of 4, e.g. `BBL7-K9Q2-MXD4-TPRA` (about 80 bits). Only the
/// lower-case sha256 hex of the normalised key is stored, as the document id
/// of `Businesses/{bid}/AdminKeys/{hash}`; the rules hash the activation
/// proof the same way.
class LicenceKey {
  static const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const length = 16;
  static const groupSize = 4;

  /// The key as shown to people, e.g. `BBL7-K9Q2-MXD4-TPRA`.
  final String formatted;

  const LicenceKey._(this.formatted);

  /// A new random key. Pass [random] only in tests; production uses
  /// `Random.secure()`.
  factory LicenceKey.generate([Random ? random]) {
    var source = random ?? Random.secure();
    var buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(alphabet[source.nextInt(alphabet.length)]);
    }
    return LicenceKey._(format(buffer.toString()));
  }

  /// Upper case without dashes or whitespace: what is hashed and what the
  /// activation batch sends as `proof`.
  String get normalised => normalise(formatted);

  /// sha256 hex (lower case) of [normalised]: the AdminKeys document id.
  String get hash => hashOf(formatted);

  /// Last 4 characters of [normalised], stored to identify the key in lists.
  String get last4 => normalised.substring(normalised.length - 4);

  static String normalise(String key) => key.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  static String hashOf(String key) => sha256.convert(utf8.encode(normalise(key))).toString();

  /// Groups a normalised key in blocks of [groupSize] joined by dashes.
  static String format(String key) {
    var clean = normalise(key);
    var groups = <String>[];
    for (var i = 0; i < clean.length; i += groupSize) {
      groups.add(clean.substring(i, min(i + groupSize, clean.length)));
    }
    return groups.join('-');
  }

  /// True when [key] normalises to [length] characters of [alphabet].
  static bool isWellFormed(String key) {
    var clean = normalise(key);
    if (clean.length != length) return false;
    for (var i = 0; i < clean.length; i++) {
      if (!alphabet.contains(clean[i])) return false;
    }
    return true;
  }

  @override
  String toString() => 'LicenceKey(****-$last4)';
}
