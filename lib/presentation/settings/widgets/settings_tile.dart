import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Card row of the Settings page: icon in a soft circle, title, optional
/// subtitle and a chevron (or [trailing]).
class SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String ? subtitle;
  final VoidCallback ? onTap;
  final Color ? color;
  final Widget ? trailing;

  const SettingsTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.color,
    this.trailing,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var accent = color ?? (context.isDarkMode ? palette.textEmphasis : palette.primary);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: AppDecor.card(context),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Container(
                  height: 42,
                  width: 42,
                  decoration: BoxDecoration(
                    color: color == null ? palette.primarySoft : color!.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 22, color: accent),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                          color: color ?? palette.textEmphasis,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: TextStyle(fontSize: 12, color: palette.textMuted)),
                      ],
                    ],
                  ),
                ),
                trailing ?? Icon(Icons.chevron_right_rounded, color: color ?? palette.iconMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
