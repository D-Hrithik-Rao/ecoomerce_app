import 'package:babli_fashion/common/widgets/theme/theme_mode_selector.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

class AppearanceTile extends StatelessWidget {
  const AppearanceTile({super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppDecor.card(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 42,
                width: 42,
                decoration: BoxDecoration(color: palette.primarySoft, shape: BoxShape.circle),
                child: Icon(
                  Icons.palette_outlined,
                  size: 22,
                  color: context.isDarkMode ? palette.textEmphasis : palette.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Appearance',
                      style: TextStyle(fontWeight: FontWeight.w500, fontSize: 16, color: palette.textEmphasis),
                    ),
                    const SizedBox(height: 2,),
                    Text(
                      'Choose a light or dark look. System follows your device setting.',
                      style: TextStyle(color: palette.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14,),
          const ThemeModeSelector()
        ],
      ),
    );
  }
}
