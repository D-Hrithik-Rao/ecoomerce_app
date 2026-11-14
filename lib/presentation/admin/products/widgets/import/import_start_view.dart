import 'dart:math' as math;

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:flutter/material.dart';

import '../admin_form_theme.dart';
import 'import_columns_reference.dart';

/// First screen of the bulk upload: what it does, the template download, the
/// column reference and "Choose file". Two panes on wide screens.
class ImportStartView extends StatelessWidget {
  final bool preparingTemplate;
  final VoidCallback onDownloadTemplate;
  final VoidCallback onChooseFile;

  const ImportStartView({
    required this.preparingTemplate,
    required this.onDownloadTemplate,
    required this.onChooseFile,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.maxWidth;
        var stretchButtons = width < 600;
        var intro = const _Intro();
        var download = _StepCard(
          number: 1,
          title: 'Download the template',
          message: 'An Excel file with the right columns, and an Instructions sheet that lists your '
            'categories and the color names you can use.',
          action: _button(
            stretch: stretchButtons,
            filled: false,
            onPressed: preparingTemplate ? null : onDownloadTemplate,
            icon: preparingTemplate ? const AdminSpinner() : const Icon(Icons.download_rounded),
            label: preparingTemplate ? 'Preparing template…' : 'Download template',
          ),
        );
        var maxMegabytes = ProductSpreadsheetCodec.maxFileBytes ~/ (1024 * 1024);
        var choose = _StepCard(
          number: 2,
          title: 'Fill it in and choose the file',
          message: 'Add one product per row, up to ${ProductImportColumns.maxRowsLabel} rows. Save it as Excel '
            '(.xlsx) or CSV (.csv), at most $maxMegabytes MB. An export from your billing or ERP software works '
            'too: you match its columns once.',
          action: _button(
            stretch: stretchButtons,
            filled: true,
            onPressed: preparingTemplate ? null : onChooseFile,
            icon: const Icon(Icons.upload_file_rounded),
            label: 'Choose file',
          ),
        );

        if (width >= 960) {
          var side = math.max(24.0, (width - 1200) / 2);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(side, 24, side, 32),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      intro,
                      const SizedBox(height: 20),
                      download,
                      const SizedBox(height: 16),
                      choose,
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                const Expanded(
                  flex: 6,
                  child: ImportColumnsReference(collapsible: false),
                ),
              ],
            ),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  intro,
                  const SizedBox(height: 20),
                  download,
                  const SizedBox(height: 16),
                  ImportColumnsReference(initiallyExpanded: width >= 600),
                  const SizedBox(height: 16),
                  choose,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _button({
    required bool stretch,
    required bool filled,
    required VoidCallback ? onPressed,
    required Widget icon,
    required String label,
  }) {
    var button = filled
      ? FilledButton.icon(onPressed: onPressed, icon: icon, label: Text(label))
      : OutlinedButton.icon(onPressed: onPressed, icon: icon, label: Text(label));
    // 48 dp: the smallest tap target on Android.
    if (stretch) return SizedBox(width: double.infinity, height: 48, child: button);
    return Align(alignment: Alignment.centerLeft, child: SizedBox(height: 48, child: button));
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Add or update many products at once',
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Use an Excel (.xlsx) or CSV file with one product per row. The SKU column links each row '
            'to a product: a row with an SKU that is already in your catalog updates that product, '
            'any other row adds a new one. You can check every row before anything is saved.',
          style: TextStyle(color: palette.textMuted, fontSize: 14, height: 1.4),
        ),
      ],
    );
  }
}

/// Numbered step with its explanation and button.
class _StepCard extends StatelessWidget {
  final int number;
  final String title;
  final String message;
  final Widget action;

  const _StepCard({
    required this.number,
    required this.title,
    required this.message,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.primary.withValues(alpha: context.isDarkMode ? 0.45 : 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: palette.textEmphasis,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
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
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: TextStyle(color: palette.textMuted, fontSize: 14, height: 1.35)),
            const SizedBox(height: 16),
            action,
          ],
        ),
      ),
    );
  }
}
