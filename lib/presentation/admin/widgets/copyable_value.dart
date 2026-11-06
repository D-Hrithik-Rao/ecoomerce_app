import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'admin_feedback.dart';

/// A value (licence key, id, link) shown in a monospace box with a Copy
/// button. [large] is for values the person must read out or type, such as
/// a licence key shown once.
class CopyableValue extends StatelessWidget {
  final String value;
  final String ? label;
  final bool large;
  final String copiedMessage;

  const CopyableValue({
    required this.value,
    this.label,
    this.large = false,
    this.copiedMessage = 'Copied',
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: TextStyle(color: palette.textMuted, fontSize: 13)),
          const SizedBox(height: 6),
        ],
        Container(
          padding: EdgeInsets.fromLTRB(12, large ? 10 : 4, 4, large ? 10 : 4),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  value,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontFamily: 'monospace',
                    fontFamilyFallback: const ['Courier New', 'Courier'],
                    fontSize: large ? 22 : 14,
                    fontWeight: large ? FontWeight.w700 : FontWeight.w400,
                    letterSpacing: large ? 1.5 : 0,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy_rounded, size: 20),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: value));
                  if (context.mounted) showAdminMessage(context, copiedMessage);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
