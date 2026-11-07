import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The branding documents last read on this device (`PlatformSettings/
/// branding`, `Public/profile`, `Settings/store`), so an offline or slow
/// start shows the business's own name and logo instead of the defaults.
/// Only text, number and boolean values are kept (no secrets are in these
/// public documents).
abstract class BrandingDocumentCache {
  /// Documents by name (`platform`, `profile`, `store`); empty when none.
  Future<Map<String, Map<String, dynamic>>> read();

  Future<void> write(Map<String, Map<String, dynamic>> documents);
}

class SharedPreferencesBrandingCache implements BrandingDocumentCache {
  final String _key;

  /// One entry per business id, so builds never share a cache.
  SharedPreferencesBrandingCache(String businessId) : _key = 'branding.documents.$businessId';

  @override
  Future<Map<String, Map<String, dynamic>>> read() async {
    try {
      var raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return {};
      var decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (var entry in decoded.entries)
          if (entry.value is Map) entry.key as String: Map<String, dynamic>.from(entry.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> write(Map<String, Map<String, dynamic>> documents) async {
    try {
      var plain = {
        for (var entry in documents.entries)
          entry.key: {
            for (var field in entry.value.entries)
              if (field.value == null || field.value is String || field.value is num || field.value is bool)
                field.key: field.value,
          },
      };
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(plain));
    } catch (_) {
      // The cache is optional.
    }
  }
}
