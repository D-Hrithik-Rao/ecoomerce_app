import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Muted explanatory line with a leading icon, used in the user detail
/// sections.
class UserSectionNote extends StatelessWidget {
  final IconData icon;
  final String text;

  const UserSectionNote({
    required this.icon,
    required this.text,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: palette.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: palette.textMuted, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}
