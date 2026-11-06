import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ThemeCubit extends Cubit<ThemeMode> {

  final ThemePreferences _preferences;

  ThemeCubit(this._preferences) : super(_preferences.read());

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == state) return;
    emit(mode);
    await _preferences.write(mode);
  }

  /// Switches to the opposite of what is currently on screen.
  Future<void> toggle(Brightness currentBrightness) {
    return setThemeMode(
      currentBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark
    );
  }
}
