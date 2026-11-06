import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the user's light/dark/system choice across app restarts.
class ThemePreferences {

  static const storageKey = 'app_theme_mode';

  /// The app originally shipped dark-only, so dark stays the default.
  static const defaultMode = ThemeMode.dark;

  final SharedPreferences ? _prefs;

  ThemePreferences(this._prefs);

  static Future<ThemePreferences> load() async {
    try {
      return ThemePreferences(await SharedPreferences.getInstance());
    } catch (_) {
      // Storage unavailable: fall back to the default theme for this session.
      return ThemePreferences(null);
    }
  }

  ThemeMode read() {
    switch (_prefs?.getString(storageKey)) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return defaultMode;
    }
  }

  Future<void> write(ThemeMode mode) async {
    try {
      await _prefs?.setString(storageKey, mode.name);
    } catch (_) {
      // Keep the in-memory choice even if it cannot be saved.
    }
  }
}
