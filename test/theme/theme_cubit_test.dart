import 'package:babli_fashion/common/bloc/theme/theme_cubit.dart';
import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ThemePreferences> _preferences(Map<String, Object> stored) async {
  SharedPreferences.setMockInitialValues(stored);
  return ThemePreferences(await SharedPreferences.getInstance());
}

void main() {
  test('defaults to the original dark theme when nothing is saved', () async {
    var cubit = ThemeCubit(await _preferences({}));
    expect(cubit.state, ThemeMode.dark);
  });

  test('saves the choice and restores it after a restart', () async {
    var first = ThemeCubit(await _preferences({}));
    await first.setThemeMode(ThemeMode.light);
    expect(first.state, ThemeMode.light);

    // A new SharedPreferences instance reads what the previous run stored.
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ThemePreferences.storageKey), 'light');
    var restarted = ThemeCubit(ThemePreferences(prefs));
    expect(restarted.state, ThemeMode.light);
  });

  test('restores the system option', () async {
    var cubit = ThemeCubit(await _preferences({ThemePreferences.storageKey: 'system'}));
    expect(cubit.state, ThemeMode.system);
  });

  test('toggle flips the theme that is currently on screen', () async {
    var cubit = ThemeCubit(await _preferences({ThemePreferences.storageKey: 'system'}));
    await cubit.toggle(Brightness.dark);
    expect(cubit.state, ThemeMode.light);
    await cubit.toggle(Brightness.light);
    expect(cubit.state, ThemeMode.dark);
  });

  test('ignores unknown stored values', () async {
    var cubit = ThemeCubit(await _preferences({ThemePreferences.storageKey: 'sepia'}));
    expect(cubit.state, ThemePreferences.defaultMode);
  });

  test('works without storage (falls back to the default, keeps changes in memory)', () async {
    var cubit = ThemeCubit(ThemePreferences(null));
    expect(cubit.state, ThemePreferences.defaultMode);
    await cubit.setThemeMode(ThemeMode.light);
    expect(cubit.state, ThemeMode.light);
  });
}
