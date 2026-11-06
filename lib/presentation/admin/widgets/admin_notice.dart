import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Tinted inline message (information, warning, error) for admin screens,
/// e.g. above lists or in forms. [color] (default: the palette's info color)
/// tints the box and the icon; the text keeps the primary text color so it
/// stays readable in both themes. Optional bold [title] above the message
/// and an [action] (e.g. a retry button) below it.
class AdminNotice extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color ? color;
  final String ? title;
  final Widget ? action;

  const AdminNotice({
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.color,
    this.title,
    this.action,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var tint = color ?? palette.info;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: context.isDarkMode ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(color: palette.textPrimary, fontSize: 13, height: 1.35),
                ),
                if (action != null) ...[
                  const SizedBox(height: 4),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
