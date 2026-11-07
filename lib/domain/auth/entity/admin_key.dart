import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Licence keys that turn an account of this business into an admin
/// (MULTI_BUSINESS_SPEC.md §0, §0.1). The Super Admin app shows a key like
/// `BBL7-K9Q2-MXD4-TPRA` once and stores only
/// `Businesses/{bid}/AdminKeys/{sha256 hex}` of the normalised key.
class AdminKey {
  AdminKey._();

  /// Characters a key is made of (no 0/O, 1/I look-alikes).
  static const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Characters in a key, without the dashes.
  static const length = 16;

  /// Upper case, without dashes and spaces: `bbl7-k9q2 mxd4-tpra` ->
  /// `BBL7K9Q2MXD4TPRA`. This is also the `proof` the activation writes.
  static String normalise(String key) => key.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  /// Lower-case sha256 hex of the normalised [key]: the AdminKeys document
  /// id.
  static String hashOf(String key) => sha256.convert(utf8.encode(normalise(key))).toString();

  /// Why [key] can't be a licence key, or null when it looks like one.
  static String ? formatError(String key) {
    var normalised = normalise(key);
    if (normalised.isEmpty) return 'Enter the admin key.';
    if (normalised.length != length || normalised.split('').any((c) => !alphabet.contains(c))) {
      return 'Enter the 16-character key exactly as you received it, e.g. BBL7-K9Q2-MXD4-TPRA.';
    }
    return null;
  }

  /// Last 4 characters of the normalised [key] (stored with the key, safe to
  /// show and log).
  static String last4(String key) {
    var normalised = normalise(key);
    return normalised.length <= 4 ? normalised : normalised.substring(normalised.length - 4);
  }
}

/// What a licence-key activation attempt that did not fail led to.
enum AdminKeyActivation {
  /// The ONE activation batch committed: the account is now an admin.
  activated,

  /// The account already held the admin role; the key stays unused.
  alreadyAdmin,

  /// The key is bound to the account's email, which is not verified yet. A
  /// verification email was sent and the account stays signed in: the user
  /// opens the link, then taps Continue (firestore.rules require a verified
  /// email for bound keys).
  verificationSent,

  /// Continue was tapped, but the email is still not verified.
  stillUnverified,
}
