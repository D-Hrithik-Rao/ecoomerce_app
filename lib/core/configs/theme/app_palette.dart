import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Theme-dependent colors. Read them with `context.palette` (see
/// `theme_extensions.dart`) instead of using [AppColors] or [Colors] directly,
/// so every screen renders correctly in both themes.
///
/// The dark values reproduce the app's original look exactly; the light
/// values keep text at WCAG AA contrast (4.5:1) on [background] and
/// [secondBackground].
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  /// Scaffold / page background and full-width panels.
  final Color background;

  /// Cards, tiles, pills, text-field fill, unselected options.
  final Color secondBackground;

  /// Brand color for fills, selected states and accent text. Use this rather
  /// than `ColorScheme.primary`, which stays Flutter's default in dark mode.
  final Color primary;

  /// Text and icons on [primary] (button labels, selected options).
  final Color onPrimary;

  /// Default body text color (what unstyled Text uses).
  final Color textPrimary;

  /// Strong text that was hardcoded white in the dark design.
  final Color textEmphasis;

  /// Secondary text: labels, captions, struck-through prices.
  final Color textMuted;

  /// Text field hints.
  final Color hint;

  /// Icons on [background] / [secondBackground].
  final Color icon;

  /// Low-emphasis icons (close buttons and similar).
  final Color iconMuted;

  /// Dividers and outlines on admin cards and lists.
  final Color border;

  /// Hairline that separates white-on-white areas in the light theme;
  /// transparent in dark.
  final Color divider;

  /// 3:1 outline for small indicators (status dots, color swatches) in the
  /// light theme; transparent in dark.
  final Color outlineStrong;

  /// Border of the rounded search fields.
  final Color inputOutline;

  /// Not-yet-reached step of the order status timeline (with [outlineStrong]).
  final Color statusPending;

  final Color danger;
  final Color onDanger;
  final Color success;
  final Color warning;
  final Color info;

  /// Behind product and category images.
  final Color imageBackground;

  /// Behind the profile avatar.
  final Color avatarPlaceholder;

  final Color snackBarBackground;
  final Color snackBarText;

  /// Brand-colored screens (splash, order placed) whose artwork is white.
  final Color brandBackground;

  /// Raised surfaces: product, cart and settings cards.
  final Color card;

  /// Soft brand tint: badges, selected chips, icon circles.
  final Color primarySoft;

  /// Soft shadow under cards (transparent in dark, where cards stand out by
  /// color).
  final Color shadow;

  const AppPalette({
    required this.background,
    required this.secondBackground,
    required this.primary,
    required this.onPrimary,
    required this.textPrimary,
    required this.textEmphasis,
    required this.textMuted,
    required this.hint,
    required this.icon,
    required this.iconMuted,
    required this.border,
    required this.divider,
    required this.outlineStrong,
    required this.inputOutline,
    required this.statusPending,
    required this.danger,
    required this.onDanger,
    required this.success,
    required this.warning,
    required this.info,
    required this.imageBackground,
    required this.avatarPlaceholder,
    required this.snackBarBackground,
    required this.snackBarText,
    required this.brandBackground,
    required this.card,
    required this.primarySoft,
    required this.shadow,
  });

  /// The app's original dark look.
  static const dark = AppPalette(
    background: AppColors.background,
    secondBackground: AppColors.secondBackground,
    primary: AppColors.primary,
    onPrimary: Colors.white,
    textPrimary: Color(0xffE6E0E9),
    textEmphasis: Colors.white,
    textMuted: Color(0xff9E9E9E),
    hint: Color(0xffA7A7A7),
    icon: Colors.white,
    iconMuted: Color(0xffCAC4D0),
    border: Color(0xff4A4458),
    divider: Colors.transparent,
    outlineStrong: Colors.transparent,
    inputOutline: Colors.black,
    statusPending: Colors.white,
    danger: Color(0xffFF8383),
    onDanger: Colors.white,
    success: Color(0xff6FCF97),
    warning: Color(0xffF2C94C),
    info: Color(0xff7FB2FF),
    imageBackground: Colors.white,
    avatarPlaceholder: AppColors.secondBackground,
    snackBarBackground: AppColors.background,
    snackBarText: Colors.white,
    brandBackground: AppColors.primary,
    card: AppColors.secondBackground,
    primarySoft: Color(0xff3B3156),
    shadow: Colors.transparent,
  );

  /// White theme: white surfaces with soft lavender accents.
  static const light = AppPalette(
    background: AppColors.backgroundLight,
    secondBackground: AppColors.secondBackgroundLight,
    primary: AppColors.primaryLight,
    onPrimary: Colors.white,
    textPrimary: Color(0xff222222),
    textEmphasis: Color(0xff222222),
    // A shade darker than #777777 so muted text stays at 4.5:1 on lavender.
    textMuted: Color(0xff6E6E6E),
    hint: Color(0xff6E6E6E),
    icon: Color(0xff222222),
    iconMuted: Color(0xff5C5C5C),
    border: Color(0xffEAE6EF),
    divider: Color(0xffEAE6EF),
    outlineStrong: Color(0xff8A8A8A),
    inputOutline: Color(0xffEAE6EF),
    statusPending: Colors.white,
    danger: Color(0xffC62828),
    onDanger: Colors.white,
    success: Color(0xff1B7F3B),
    warning: Color(0xff9A5700),
    info: Color(0xff1565C0),
    imageBackground: AppColors.secondBackgroundLight,
    avatarPlaceholder: AppColors.secondBackgroundLight,
    snackBarBackground: Color(0xff222222),
    snackBarText: Colors.white,
    brandBackground: AppColors.primaryLight,
    card: Colors.white,
    primarySoft: Color(0xffEFE6FA),
    shadow: Color(0x0F2A1650),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? secondBackground,
    Color? primary,
    Color? onPrimary,
    Color? textPrimary,
    Color? textEmphasis,
    Color? textMuted,
    Color? hint,
    Color? icon,
    Color? iconMuted,
    Color? border,
    Color? divider,
    Color? outlineStrong,
    Color? inputOutline,
    Color? statusPending,
    Color? danger,
    Color? onDanger,
    Color? success,
    Color? warning,
    Color? info,
    Color? imageBackground,
    Color? avatarPlaceholder,
    Color? snackBarBackground,
    Color? snackBarText,
    Color? brandBackground,
    Color? card,
    Color? primarySoft,
    Color? shadow,
  }) {
    return AppPalette(
      background: background ?? this.background,
      secondBackground: secondBackground ?? this.secondBackground,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      textPrimary: textPrimary ?? this.textPrimary,
      textEmphasis: textEmphasis ?? this.textEmphasis,
      textMuted: textMuted ?? this.textMuted,
      hint: hint ?? this.hint,
      icon: icon ?? this.icon,
      iconMuted: iconMuted ?? this.iconMuted,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      outlineStrong: outlineStrong ?? this.outlineStrong,
      inputOutline: inputOutline ?? this.inputOutline,
      statusPending: statusPending ?? this.statusPending,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      imageBackground: imageBackground ?? this.imageBackground,
      avatarPlaceholder: avatarPlaceholder ?? this.avatarPlaceholder,
      snackBarBackground: snackBarBackground ?? this.snackBarBackground,
      snackBarText: snackBarText ?? this.snackBarText,
      brandBackground: brandBackground ?? this.brandBackground,
      card: card ?? this.card,
      primarySoft: primarySoft ?? this.primarySoft,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: mix(background, other.background),
      secondBackground: mix(secondBackground, other.secondBackground),
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      textPrimary: mix(textPrimary, other.textPrimary),
      textEmphasis: mix(textEmphasis, other.textEmphasis),
      textMuted: mix(textMuted, other.textMuted),
      hint: mix(hint, other.hint),
      icon: mix(icon, other.icon),
      iconMuted: mix(iconMuted, other.iconMuted),
      border: mix(border, other.border),
      divider: mix(divider, other.divider),
      outlineStrong: mix(outlineStrong, other.outlineStrong),
      inputOutline: mix(inputOutline, other.inputOutline),
      statusPending: mix(statusPending, other.statusPending),
      danger: mix(danger, other.danger),
      onDanger: mix(onDanger, other.onDanger),
      success: mix(success, other.success),
      warning: mix(warning, other.warning),
      info: mix(info, other.info),
      imageBackground: mix(imageBackground, other.imageBackground),
      avatarPlaceholder: mix(avatarPlaceholder, other.avatarPlaceholder),
      snackBarBackground: mix(snackBarBackground, other.snackBarBackground),
      snackBarText: mix(snackBarText, other.snackBarText),
      brandBackground: mix(brandBackground, other.brandBackground),
      card: mix(card, other.card),
      primarySoft: mix(primarySoft, other.primarySoft),
      shadow: mix(shadow, other.shadow),
    );
  }
}
