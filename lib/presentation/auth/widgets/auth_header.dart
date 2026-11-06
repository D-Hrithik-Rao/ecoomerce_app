import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Title and subtitle at the top of the sign-in and sign-up screens.
class AuthHeader extends StatelessWidget {
  final String title;
  final String ? subtitle;

  const AuthHeader({
    required this.title,
    this.subtitle,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: palette.textEmphasis),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 15, height: 1.4, color: palette.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Style of the tappable part of "Don't have an account? Create one".
TextStyle authLinkStyle(BuildContext context) {
  return TextStyle(
    fontWeight: FontWeight.w700,
    color: context.isDarkMode ? context.palette.textEmphasis : context.palette.primary,
  );
}
