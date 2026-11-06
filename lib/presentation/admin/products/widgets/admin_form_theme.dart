import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

export 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';

/// Background for dropdown menus: matches the popup menus of each theme.
Color adminMenuColor(BuildContext context) {
  var palette = context.palette;
  return context.isDarkMode ? palette.secondBackground : palette.background;
}

/// Small brand-colored progress indicator for buttons and tiles.
class AdminSpinner extends StatelessWidget {
  final double size;
  final Color ? color;

  const AdminSpinner({this.size = 18, this.color, super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color ?? context.palette.primary,
      ),
    );
  }
}

/// Inline error text under a non-text form section (sizes, colors, images).
class AdminFieldError extends StatelessWidget {
  final String ? message;

  const AdminFieldError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: palette.danger),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message!,
              style: TextStyle(color: palette.danger, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Muted explanatory text used in forms and headers.
class AdminHint extends StatelessWidget {
  final String text;
  final IconData ? icon;

  const AdminHint(this.text, {this.icon, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var label = Text(text, style: TextStyle(color: palette.textMuted, fontSize: 13));
    if (icon == null) return label;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: palette.textMuted),
        ),
        const SizedBox(width: 6),
        Expanded(child: label),
      ],
    );
  }
}

/// Warning/info banner shown above lists (e.g. when category names could
/// not be loaded).
class AdminNotice extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color ? accent;
  final Widget ? action;

  const AdminNotice({
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.accent,
    this.action,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var color = accent ?? palette.info;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: TextStyle(color: palette.textPrimary, fontSize: 13)),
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
