import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Reading or importing a file: a spinner, or a progress bar when
/// [progressBar] is set, with a title, a message and an optional [footer].
class ImportProgressView extends StatelessWidget {
  final String title;
  final String ? message;

  /// Shows a progress bar instead of the spinner.
  final bool progressBar;

  /// How full the [progressBar] is, 0 to 1; null makes it move without
  /// showing an amount (e.g. before the first rows are saved).
  final double ? progress;

  /// Shown under the progress bar, e.g. "12 of 40 rows".
  final String ? progressLabel;
  final Widget ? footer;

  const ImportProgressView({
    required this.title,
    this.message,
    this.progressBar = false,
    this.progress,
    this.progressLabel,
    this.footer,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!progressBar)
                Center(child: CircularProgressIndicator(color: palette.primary))
              else
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: palette.secondBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.cloud_upload_outlined, size: 36, color: palette.textMuted),
                  ),
                ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted),
                ),
              ],
              if (progressBar) ...[
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    color: palette.primary,
                    backgroundColor: palette.border,
                  ),
                ),
              ],
              if (progressLabel != null) ...[
                const SizedBox(height: 8),
                Text(
                  progressLabel!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted, fontSize: 13),
                ),
              ],
              if (footer != null) ...[
                const SizedBox(height: 24),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
