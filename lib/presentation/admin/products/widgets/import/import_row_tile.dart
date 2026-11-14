import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../../helpers/import_display.dart';

/// "New" / "Update" / "No changes" / "Error".
class ImportActionBadge extends StatelessWidget {
  final ProductImportAction action;

  const ImportActionBadge({required this.action, super.key});

  @override
  Widget build(BuildContext context) {
    return StatusPill(label: importActionLabel(action), color: importActionColor(context, action));
  }
}

/// An error (danger color) or warning (warning color) about a row. The
/// planner's messages name the column they are about ("Price "abc" is not a
/// number..."), so they are shown as written, without a column prefix.
class ImportIssueLine extends StatelessWidget {
  final ProductImportIssue issue;
  final bool isError;

  const ImportIssueLine({
    required this.issue,
    required this.isError,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var color = isError ? palette.danger : palette.warning;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
              size: 16,
              color: color,
              semanticLabel: isError ? 'Error' : 'Warning',
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              issue.message,
              style: TextStyle(color: color, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of the preview: row number, SKU, title, what importing it does,
/// its errors and warnings and, for updates, the columns that change.
class ImportRowTile extends StatelessWidget {
  final ProductImportRow row;
  final VoidCallback onTap;

  const ImportRowTile({
    required this.row,
    required this.onTap,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var sku = row.sku.trim().isEmpty ? 'No SKU' : row.sku.trim();
    var title = row.title.trim().isEmpty ? 'No title' : row.title.trim();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    // Centres the first line on the badge.
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${importRowLabel(row)} · $sku · ',
                              style: TextStyle(color: palette.textMuted),
                            ),
                            TextSpan(
                              text: title,
                              style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ImportActionBadge(action: row.action),
                ],
              ),
              for (var error in row.errors) ImportIssueLine(issue: error, isError: true),
              for (var warning in row.warnings) ImportIssueLine(issue: warning, isError: false),
              if (row.action == ProductImportAction.update && row.changes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Changes: ${row.changes.map(importColumnName).join(', ')}',
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
