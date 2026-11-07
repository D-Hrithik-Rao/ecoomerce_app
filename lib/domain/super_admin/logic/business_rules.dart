import 'dart:ui' show Color;

import '../entities/business.dart';

/// Form validation that mirrors `firestore.rules` (validBusiness and
/// friends), so the Super Admin sees a clear message instead of
/// "permission denied". Each validator returns null when the value is fine.
class BusinessRules {
  BusinessRules._();

  /// The project-pool slot (`tenantId ''`) is reserved for this business.
  static const projectPoolBusinessId = 'babli';

  static final businessIdPattern = RegExp(r'^[a-z][a-z0-9-]{2,29}$');

  /// Identity Platform tenant ids (the rules' validTenantId).
  static final tenantIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]{0,127}$');
  static final _gstin = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
  static final _hexColor = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _androidId = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$');

  static String ? businessId(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return 'Enter a business id';
    if (!businessIdPattern.hasMatch(v)) {
      return '3-30 characters: lower-case letters, digits and hyphens, starting with a letter';
    }
    // "new" is the create-business route of the Super Admin app.
    if (v == 'new') return '"new" is reserved';
    return null;
  }

  static String ? requiredText(String ? value, String label, {int max = 100}) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return 'Enter the $label';
    if (v.length > max) return 'At most $max characters';
    return null;
  }

  static String ? maxLength(String ? value, int max) {
    if ((value ?? '').trim().length > max) return 'At most $max characters';
    return null;
  }

  static String ? gstin(String ? value) {
    var v = (value ?? '').trim().toUpperCase();
    if (v.isEmpty) return null;
    if (!_gstin.hasMatch(v)) return 'Not a valid 15-character GSTIN';
    return null;
  }

  static String ? optionalEmail(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (v.length > 320 || !_email.hasMatch(v)) return 'Not a valid email address';
    return null;
  }

  static String ? optionalPhone(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (v.length > 32 || !RegExp(r'^\+?[0-9 ()-]{6,}$').hasMatch(v)) return 'Not a valid phone number';
    return null;
  }

  /// Empty, or an https URL (the rules refuse anything else). The scheme
  /// must be lower case: the rules and the store app compare "https://"
  /// exactly, although Uri would accept "HTTPS".
  static String ? optionalHttpsUrl(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (v.length > 2048) return 'URL is too long';
    var uri = Uri.tryParse(v);
    if (!v.startsWith('https://') || uri == null || uri.host.isEmpty) return 'Must start with https:// (lower case)';
    return null;
  }

  static String ? optionalColor(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (!_hexColor.hasMatch(v)) return 'Use #RRGGBB, e.g. #E91E63';
    return null;
  }

  static String ? optionalAndroidId(String ? value) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (v.length > 150 || !_androidId.hasMatch(v)) return 'e.g. com.example.shop';
    return null;
  }

  /// A money amount: required, a number between [min] and [max].
  static String ? amount(String ? value, {num min = 0, num max = 10000000, bool allowEmpty = false, bool positive = false}) {
    var v = (value ?? '').trim();
    if (v.isEmpty) return allowEmpty ? null : 'Enter an amount';
    var n = num.tryParse(v);
    if (n == null || !n.isFinite) return 'Enter a number';
    if (positive && n <= 0) return 'Must be more than 0';
    if (n < min) return 'Must be at least $min';
    if (n > max) return 'Must be at most $max';
    return null;
  }

  /// Parses `#RRGGBB` / `#AARRGGBB`, or null.
  static Color ? parseColor(String ? value) {
    var v = (value ?? '').trim();
    if (!_hexColor.hasMatch(v)) return null;
    var hex = v.substring(1);
    if (hex.length == 6) hex = 'FF$hex';
    return Color(int.parse(hex, radix: 16));
  }

  /// Problems with using [tenantId] for business [businessId], given the
  /// other businesses. Returns `(error, warning)`: an error blocks saving.
  /// Works from the businesses list; saving also checks the
  /// `Tenants/{tenantId}` mapping, and the rules have the final word.
  static ({String ? error, String ? warning}) tenantCheck({
    required String businessId,
    required String tenantId,
    required Iterable<BusinessRecord> others,
  }) {
    var t = tenantId.trim();
    var otherList = others.where((b) => b.id != businessId).toList();
    if (t.length > 128) return (error: 'Tenant id is too long', warning: null);
    if (t.isNotEmpty && !tenantIdPattern.hasMatch(t)) {
      return (error: 'Letters, digits and hyphens only, as shown in Identity Platform > Tenants', warning: null);
    }
    if (t.isNotEmpty) {
      var clash = otherList.where((b) => b.profile.tenantId == t);
      if (clash.isNotEmpty) {
        return (error: 'Tenant "$t" already belongs to ${clash.first.id}', warning: null);
      }
      return (error: null, warning: null);
    }
    var poolUser = otherList.where((b) => b.profile.tenantId.isEmpty);
    if (poolUser.isNotEmpty) {
      return (
        error: 'The project pool (empty tenant id) is already used by ${poolUser.first.id}. '
          'Create a tenant first and paste its id.',
        warning: null,
      );
    }
    if (businessId != projectPoolBusinessId) {
      return (
        error: null,
        warning: 'An empty tenant id uses the project pool, which is reserved for '
          '"$projectPoolBusinessId". Saving will be refused unless Tenants/_default names this business.',
      );
    }
    return (error: null, warning: null);
  }
}
