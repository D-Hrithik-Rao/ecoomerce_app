import 'package:babli_fashion/core/configs/theme/app_palette.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.x contrast ratio.
double contrast(Color a, Color b) {
  var la = a.computeLuminance();
  var lb = b.computeLuminance();
  var lighter = la > lb ? la : lb;
  var darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('light palette meets WCAG AA (4.5:1) for text', () {
    const p = AppPalette.light;
    final pairs = <String, List<Color>>{
      'textPrimary on background': [p.textPrimary, p.background],
      'textPrimary on secondBackground': [p.textPrimary, p.secondBackground],
      'textMuted on background': [p.textMuted, p.background],
      'textMuted on secondBackground': [p.textMuted, p.secondBackground],
      'hint on secondBackground': [p.hint, p.secondBackground],
      'onPrimary on primary': [p.onPrimary, p.primary],
      'primary text on background': [p.primary, p.background],
      'primary text on secondBackground': [p.primary, p.secondBackground],
      'danger on secondBackground': [p.danger, p.secondBackground],
      'success on background': [p.success, p.background],
      'warning on background': [p.warning, p.background],
      'info on background': [p.info, p.background],
      'snackbar text': [p.snackBarText, p.snackBarBackground],
    };
    pairs.forEach((name, colors) {
      test(name, () {
        expect(contrast(colors[0], colors[1]), greaterThanOrEqualTo(4.5));
      });
    });

    test('small indicators (outlineStrong) meet the 3:1 graphics minimum', () {
      expect(contrast(p.outlineStrong, p.background), greaterThanOrEqualTo(3.0));
      expect(contrast(p.outlineStrong, p.secondBackground), greaterThanOrEqualTo(3.0));
    });
  });

  group('dark palette keeps readable text', () {
    const p = AppPalette.dark;
    test('body and muted text', () {
      expect(contrast(p.textPrimary, p.background), greaterThanOrEqualTo(4.5));
      expect(contrast(p.textPrimary, p.secondBackground), greaterThanOrEqualTo(4.5));
      expect(contrast(p.textMuted, p.background), greaterThanOrEqualTo(4.5));
      expect(contrast(p.textMuted, p.secondBackground), greaterThanOrEqualTo(4.5));
      expect(contrast(p.hint, p.secondBackground), greaterThanOrEqualTo(4.5));
      expect(contrast(p.danger, p.secondBackground), greaterThanOrEqualTo(4.5));
    });

    test('original brand button keeps the 3:1 large-text minimum', () {
      // White on #8E6CEF is the original dark design (3.8:1); kept unchanged.
      expect(contrast(p.onPrimary, p.primary), greaterThanOrEqualTo(3.0));
    });
  });

  test('dark theme keeps the original colors', () {
    expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xff1D182A));
    expect(AppTheme.dark.primaryColor, const Color(0xff8E6CEF));
    expect(AppTheme.dark.brightness, Brightness.dark);
    expect(AppTheme.dark.inputDecorationTheme.fillColor, const Color(0xff342F3F));
    expect(AppTheme.dark.extension<AppPalette>(), AppPalette.dark);
  });

  test('light theme is a real light theme', () {
    expect(AppTheme.light.brightness, Brightness.light);
    expect(AppTheme.light.scaffoldBackgroundColor, Colors.white);
    expect(AppTheme.light.colorScheme.onSurface, AppPalette.light.textPrimary);
    expect(AppTheme.light.extension<AppPalette>(), AppPalette.light);
  });
}
