import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Styles the text fields below it for admin forms: palette colors for the
/// caret, selection, labels and helper text (otherwise focused labels and the
/// caret use `ColorScheme.primary`, Flutter's default lavender in the dark
/// theme), and a field fill that differs from the surrounding card or dialog,
/// with an outline so fields are visible on any surface.
class AdminFormTheme extends StatelessWidget {
  final Widget child;

  const AdminFormTheme({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    var palette = context.palette;
    OutlineInputBorder outline(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return Theme(
      data: theme.copyWith(
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: palette.primary,
          selectionColor: palette.primary.withValues(alpha: 0.35),
          selectionHandleColor: palette.primary,
        ),
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: palette.background,
          border: outline(palette.border),
          enabledBorder: outline(palette.border),
          disabledBorder: outline(palette.border.withValues(alpha: 0.5)),
          focusedBorder: outline(palette.primary, 1.5),
          errorBorder: outline(palette.danger),
          focusedErrorBorder: outline(palette.danger, 1.5),
          labelStyle: TextStyle(color: palette.textMuted),
          floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
            if (states.contains(WidgetState.error)) return TextStyle(color: palette.danger);
            if (states.contains(WidgetState.focused)) return TextStyle(color: palette.textEmphasis);
            return TextStyle(color: palette.textMuted);
          }),
          helperStyle: TextStyle(color: palette.textMuted),
          helperMaxLines: 3,
          errorMaxLines: 3,
          counterStyle: TextStyle(color: palette.textMuted),
          prefixIconColor: palette.iconMuted,
          suffixIconColor: palette.iconMuted,
          prefixStyle: TextStyle(color: palette.textPrimary),
        ),
      ),
      child: child,
    );
  }
}
