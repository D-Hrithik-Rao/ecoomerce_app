import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_palette.dart';

class AppTheme {

  /// The app's original dark theme, unchanged, plus the [AppPalette]
  /// extension and styling for components the customer screens never used
  /// (admin navigation, dialogs, chips, switches...).
  static final ThemeData dark = ThemeData(
    primaryColor: AppColors.primary,
    scaffoldBackgroundColor: AppColors.background,
    brightness: Brightness.dark,
    fontFamily: 'CircularStd',
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.background,
      contentTextStyle: TextStyle(color: Colors.white, fontFamily: 'CircularStd'),
    ),
    inputDecorationTheme: _inputDecoration(AppPalette.dark),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        elevation: 0,
        textStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 16, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14)
        )
      )
    )
  ).copyWith(
    extensions: const [AppPalette.dark],
    dialogTheme: _dialog(AppPalette.dark, AppPalette.dark.secondBackground),
    popupMenuTheme: _popupMenu(AppPalette.dark, AppPalette.dark.secondBackground),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: AppPalette.dark.secondBackground,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: _card(AppPalette.dark),
    dividerTheme: DividerThemeData(color: AppPalette.dark.border, thickness: 1, space: 1),
    listTileTheme: _listTile(AppPalette.dark),
    chipTheme: _chip(AppPalette.dark, alpha: 0.45),
    navigationBarTheme: _navigationBar(AppPalette.dark, alpha: 0.45),
    navigationRailTheme: _navigationRail(AppPalette.dark, alpha: 0.45),
    segmentedButtonTheme: _segmentedButton(AppPalette.dark),
    switchTheme: _switch(AppPalette.dark),
    checkboxTheme: _checkbox(AppPalette.dark),
    radioTheme: _radio(AppPalette.dark),
    filledButtonTheme: _filledButton(AppPalette.dark),
    textButtonTheme: _textButton(AppPalette.dark),
    outlinedButtonTheme: _outlinedButton(AppPalette.dark),
    floatingActionButtonTheme: _fab(AppPalette.dark),
    tabBarTheme: _tabBar(AppPalette.dark),
    tooltipTheme: _tooltip(AppPalette.dark),
  );

  static final ThemeData light = _buildLight();

  /// The app originally shipped with a single dark theme under this name.
  static ThemeData get appTheme => dark;

  static ThemeData _buildLight() {
    const p = AppPalette.light;

    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primaryLight,
      onPrimary: Colors.white,
      primaryContainer: Color(0xffEFE6FA),
      onPrimaryContainer: Color(0xff2C1150),
      secondary: AppColors.primaryLight,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xffEFE6FA),
      onSecondaryContainer: Color(0xff2C1150),
      error: Color(0xffC62828),
      onError: Colors.white,
      surface: Colors.white,
      onSurface: Color(0xff222222),
      onSurfaceVariant: Color(0xff5C5C5C),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: AppColors.secondBackgroundLight,
      surfaceContainerHigh: AppColors.secondBackgroundLight,
      surfaceContainerHighest: AppColors.secondBackgroundLight,
      outline: Color(0xff8A8A8A),
      outlineVariant: Color(0xffEAE6EF),
      inverseSurface: Color(0xff222222),
      onInverseSurface: Colors.white,
      inversePrimary: Color(0xffC9A8F0),
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      primaryColor: p.primary,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      fontFamily: 'CircularStd',
      iconTheme: IconThemeData(color: p.icon),
      extensions: const [p],
      appBarTheme: AppBarThemeData(
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: lightStatusBar,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.snackBarBackground,
        contentTextStyle: TextStyle(color: p.snackBarText, fontFamily: 'CircularStd'),
        actionTextColor: colorScheme.inversePrimary,
      ),
      inputDecorationTheme: _inputDecoration(p),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          elevation: 0,
          textStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 16, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)
          )
        )
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.primary),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.background,
        modalBackgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: p.iconMuted,
      ),
      dialogTheme: _dialog(p, Colors.white),
      popupMenuTheme: _popupMenu(p, Colors.white),
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: _card(p),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      listTileTheme: _listTile(p),
      chipTheme: _chip(p, alpha: 0.16),
      navigationBarTheme: _navigationBar(p, alpha: 0.16),
      navigationRailTheme: _navigationRail(p, alpha: 0.16),
      segmentedButtonTheme: _segmentedButton(p),
      switchTheme: _switch(p),
      checkboxTheme: _checkbox(p),
      radioTheme: _radio(p),
      filledButtonTheme: _filledButton(p),
      textButtonTheme: _textButton(p),
      outlinedButtonTheme: _outlinedButton(p),
      floatingActionButtonTheme: _fab(p),
      tabBarTheme: _tabBar(p),
      tooltipTheme: _tooltip(p),
    );
  }

  /// Status bar with dark icons for light screens. Only the status bar is
  /// set: the `SystemUiOverlayStyle.dark` constant would also force a black
  /// navigation bar.
  static const lightStatusBar = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  );

  /// Status bar with light icons for dark or brand-colored screens.
  static const darkStatusBar = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  );

  static InputDecorationThemeData _inputDecoration(AppPalette p) {
    return InputDecorationThemeData(
      filled: true,
      fillColor: p.secondBackground,
      hintStyle: TextStyle(
        color: p.hint,
        fontWeight: FontWeight.w400,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      // Light: a hairline around the lavender field; dark: borderless as
      // before (the divider is transparent there).
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.divider)
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.divider)
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.primary, width: 1.5)
      ),
      // Only visible on validated forms (admin screens).
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.danger)
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.danger, width: 1.5)
      ),
      errorStyle: TextStyle(color: p.danger),
    );
  }

  static DialogThemeData _dialog(AppPalette p, Color background) {
    return DialogThemeData(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: 'CircularStd',
        color: p.textEmphasis,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'CircularStd',
        color: p.textPrimary,
        fontSize: 15,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
  }

  static PopupMenuThemeData _popupMenu(AppPalette p, Color background) {
    return PopupMenuThemeData(
      color: background,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(fontFamily: 'CircularStd', color: p.textPrimary),
    );
  }

  static CardThemeData _card(AppPalette p) {
    return CardThemeData(
      color: p.secondBackground,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }

  static ListTileThemeData _listTile(AppPalette p) {
    return ListTileThemeData(
      iconColor: p.icon,
      textColor: p.textPrimary,
    );
  }

  static ChipThemeData _chip(AppPalette p, {required double alpha}) {
    return ChipThemeData(
      backgroundColor: p.secondBackground,
      selectedColor: p.primary.withValues(alpha: alpha),
      checkmarkColor: p.textEmphasis,
      labelStyle: TextStyle(fontFamily: 'CircularStd', color: p.textEmphasis),
      side: BorderSide(color: p.border),
    );
  }

  static NavigationBarThemeData _navigationBar(AppPalette p, {required double alpha}) {
    return NavigationBarThemeData(
      backgroundColor: p.secondBackground,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.primary.withValues(alpha: alpha),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        color: states.contains(WidgetState.selected) ? p.textEmphasis : p.textMuted,
      )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontFamily: 'CircularStd',
        fontSize: 12,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w400,
        color: states.contains(WidgetState.selected) ? p.textEmphasis : p.textMuted,
      )),
    );
  }

  static NavigationRailThemeData _navigationRail(AppPalette p, {required double alpha}) {
    return NavigationRailThemeData(
      backgroundColor: p.secondBackground,
      indicatorColor: p.primary.withValues(alpha: alpha),
      selectedIconTheme: IconThemeData(color: p.textEmphasis),
      unselectedIconTheme: IconThemeData(color: p.textMuted),
      selectedLabelTextStyle: TextStyle(
        fontFamily: 'CircularStd',
        color: p.textEmphasis,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(fontFamily: 'CircularStd', color: p.textMuted),
    );
  }

  static SegmentedButtonThemeData _segmentedButton(AppPalette p) {
    return SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? p.primary : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? p.onPrimary : p.textEmphasis),
        iconColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? p.onPrimary : p.textEmphasis),
        side: WidgetStatePropertyAll(BorderSide(color: p.border)),
      ),
    );
  }

  static SwitchThemeData _switch(AppPalette p) {
    return SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? p.onPrimary : p.textMuted),
      trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? p.primary : p.background),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? p.primary : p.textMuted),
    );
  }

  static CheckboxThemeData _checkbox(AppPalette p) {
    return CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? p.primary : Colors.transparent),
      checkColor: WidgetStatePropertyAll(p.onPrimary),
      side: BorderSide(color: p.textMuted, width: 1.5),
    );
  }

  static RadioThemeData _radio(AppPalette p) {
    return RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? p.primary : p.textMuted),
    );
  }

  static FilledButtonThemeData _filledButton(AppPalette p) {
    return FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
      ),
    );
  }

  /// True for a palette with a dark background.
  static bool isDarkPalette(AppPalette p) =>
    ThemeData.estimateBrightnessForColor(p.background) == Brightness.dark;

  static TextButtonThemeData _textButton(AppPalette p) {
    return TextButtonThemeData(
      style: TextButton.styleFrom(
        // Dark: brand purple text on #1D182A/#342F3F is below AA, so text
        // buttons use the emphasis color there.
        // Decided by the palette's brightness, so a dark palette built at
        // runtime (e.g. with a business color) gets the same treatment.
        foregroundColor: isDarkPalette(p) ? p.textEmphasis : p.primary,
        textStyle: const TextStyle(fontFamily: 'CircularStd', fontWeight: FontWeight.w700),
      ),
    );
  }

  static OutlinedButtonThemeData _outlinedButton(AppPalette p) {
    return OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.textEmphasis,
        side: BorderSide(color: p.border),
      ),
    );
  }

  static FloatingActionButtonThemeData _fab(AppPalette p) {
    return FloatingActionButtonThemeData(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
    );
  }

  static TabBarThemeData _tabBar(AppPalette p) {
    return TabBarThemeData(
      labelColor: p.textEmphasis,
      unselectedLabelColor: p.textMuted,
      indicatorColor: p.primary,
      dividerColor: p.border,
    );
  }

  static TooltipThemeData _tooltip(AppPalette p) {
    return TooltipThemeData(
      decoration: BoxDecoration(
        color: p.snackBarBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: TextStyle(fontFamily: 'CircularStd', color: p.snackBarText, fontSize: 12),
    );
  }
}
