import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Metric tile for the overview.
class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color ? accent;
  final String ? caption;
  final VoidCallback ? onTap;

  const StatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.accent,
    this.caption,
    this.onTap,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var color = accent ?? context.palette.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: context.isDarkMode ? 0.25 : 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 20, color: palette.textPrimary),
                  ),
                  const Spacer(),
                  if (onTap != null)
                    Icon(Icons.arrow_forward_ios_rounded, size: 14, color: palette.textMuted),
                ],
              ),
              const SizedBox(height: 14),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textMuted, fontSize: 13),
              ),
              if (caption != null) ...[
                const SizedBox(height: 4),
                Text(
                  caption!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textMuted, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Titled card section used on detail and overview screens.
class AdminSection extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget ? trailing;
  final EdgeInsetsGeometry padding;

  const AdminSection({
    required this.title,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Label/value row for detail screens.
class AdminInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;

  const AdminInfoRow({
    required this.label,
    required this.value,
    this.emphasize = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: TextStyle(color: palette.textMuted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: SelectableText(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
