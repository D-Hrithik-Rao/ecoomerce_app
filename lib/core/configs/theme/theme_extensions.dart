import 'package:flutter/material.dart';

import 'app_palette.dart';

extension AppThemeContext on BuildContext {
  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  TextTheme get textTheme => Theme.of(this).textTheme;

  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.dark;

  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}
