import 'dart:math' as math;

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:flutter/material.dart';

import '../../bloc/product_import_state.dart';
import '../../helpers/import_display.dart';
import '../admin_form_theme.dart';
import 'import_row_tile.dart';

/// Widest the preview list and its bottom bar get on large screens.
const importPreviewMaxWidth = 960.0;

/// The preview of a bulk upload: the file, problems with the whole file, the
/// "Update existing products" switch, the summary chips (which filter the
/// list) and every row.
class ImportPreviewView extends StatelessWidget {
  final ProductImportPreview state;
  final ImportRowFilter filter;
  final ValueChanged<ImportRowFilter> onFilterChanged;
  final ValueChanged<bool> onUpdateExistingChanged;
  final VoidCallback onChooseAnotherFile;
  final ValueChanged<ProductImportRow> onOpenRow;

  /// Back to "Match your columns" (column-matched files only).
  final VoidCallback ? onEditMapping;

  const ImportPreviewView({
    required this.state,
    required this.filter,
    required this.onFilterChanged,
    required this.onUpdateExistingChanged,
    required this.onChooseAnotherFile,
    required this.onOpenRow,
    this.onEditMapping,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var plan = state.plan;
    var fileErrors = plan.fileErrors;
    var rows = plan.rows.where(filter.matches).toList();
    var showRows = plan.rows.isNotEmpty;
    // Rows that will be imported despite a warning; a row with errors shows
    // its warnings too, but it is not imported.
    var warned = plan.importableRows.where((row) => row.warnings.isNotEmpty).length;
    var duplicates = plan.importableRows.where(importRowMayDuplicate).length;
    // Rows only update products that have an SKU, so a row meant for one of
    // these products adds a new product.
    var withoutSku = state.storeData.products
      .where((product) => ProductDraftValidator.normalizeSku(product.sku).isEmpty)
      .length;
    var creates = plan.importableRows.where((row) => row.action == ProductImportAction.create).length;

    var header = <Widget>[
      _FileCard(
        fileName: state.fileName,
        sheetName: state.table.sheetName,
        rowCount: state.table.rows.length,
        // The file errors banner below has its own button.
        onChooseAnotherFile: fileErrors.isEmpty ? onChooseAnotherFile : null,
      ),
      if (plan.isMapped) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.view_column_outlined,
          title: state.usedSavedMapping ? 'Columns matched as last time' : 'Columns matched',
          message: _mappingSummary(plan),
          action: onEditMapping == null
            ? null
            : TextButton.icon(
                onPressed: onEditMapping,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Change column matching'),
              ),
        ),
      ],
      if (fileErrors.isNotEmpty) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.error_outline_rounded,
          color: palette.danger,
          message: 'This file cannot be imported yet:\n'
            '${_bullets(fileErrors)}\n'
            'Fix the file, then choose it again.',
          action: TextButton.icon(
            onPressed: onChooseAnotherFile,
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('Choose another file'),
          ),
        ),
      ],
      if (plan.notices.isNotEmpty) ...[
        const SizedBox(height: 12),
        AdminNotice(message: _bullets(plan.notices)),
      ],
      if (withoutSku > 0 && creates > 0) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.warning_amber_rounded,
          color: palette.warning,
          message: _withoutSkuMessage(withoutSku, creates),
        ),
      ],
      if (warned > 0) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.warning_amber_rounded,
          color: palette.warning,
          message: _warningsMessage(warned, duplicates),
        ),
      ],
      if (fileErrors.isEmpty) ...[
        const SizedBox(height: 12),
        Card(
          child: SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
            // The planner's message for a refused SKU names this switch.
            title: Text(
              'Update existing products',
              style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              plan.updateExisting
                ? 'Matched by SKU. Empty cells keep the current values.'
                : 'Rows whose SKU is already in your catalog are skipped.',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
            value: plan.updateExisting,
            onChanged: onUpdateExistingChanged,
          ),
        ),
      ],
      if (showRows) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var option in ImportRowFilter.offeredFor(plan))
              ChoiceChip(
                label: Text('${option.label} (${option.count(plan)})'),
                selected: filter == option,
                onSelected: (_) => onFilterChanged(
                  filter == option ? ImportRowFilter.all : option,
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
    ];

    Widget ? empty;
    if (!showRows) {
      empty = fileErrors.isNotEmpty
        ? null
        : const AdminEmptyView(
            icon: Icons.table_rows_outlined,
            title: 'No products found',
            message: 'The file has no product rows below the header row.',
          );
    } else if (rows.isEmpty) {
      empty = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AdminEmptyView(
          icon: Icons.filter_list_off_rounded,
          title: 'No rows here',
          message: 'No row of this file is in the "${filter.label}" group.',
          action: OutlinedButton.icon(
            onPressed: () => onFilterChanged(ImportRowFilter.all),
            icon: const Icon(Icons.filter_alt_off_outlined),
            label: const Text('Show all rows'),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        var side = math.max(16.0, (constraints.maxWidth - importPreviewMaxWidth) / 2);
        var extra = rows.isEmpty ? (empty == null ? 0 : 1) : rows.length;
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          itemCount: header.length + extra,
          itemBuilder: (context, index) {
            if (index < header.length) return header[index];
            if (rows.isEmpty) return empty!;
            var row = rows[index - header.length];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ImportRowTile(row: row, onTap: () => onOpenRow(row)),
            );
          },
        );
      },
    );
  }

  /// "5619 rows → 1179 products. 647 have prices that vary by size: the lowest
  /// is used (filter "Price varies"). 12 new categories are created when you
  /// import."
  static String _mappingSummary(ProductImportPlan plan) {
    var parts = <String>[
      '${AdminFormat.plural(plan.sourceRowCount ?? plan.rows.length, 'row')} → '
        '${AdminFormat.plural(plan.rows.length, 'product')}.',
    ];
    var varies = plan.priceVariesCount;
    if (varies > 0) {
      parts.add('${varies == 1 ? '1 has a price' : '$varies have prices'} that vary by size: the lowest is used '
        '(see "Price varies").');
    }
    var newTop = [for (var category in plan.newCategories) if (!category.isSubcategory) category];
    var newSub = [for (var category in plan.newCategories) if (category.isSubcategory) category];
    String names(List<CategoryEntity> list) =>
      '(${list.take(5).map((c) => c.title).join(', ')}${list.length > 5 ? ', …' : ''})';
    if (newTop.isNotEmpty) {
      parts.add('${AdminFormat.plural(newTop.length, 'new category', 'new categories')} ${names(newTop)} '
        '${newTop.length == 1 ? 'is' : 'are'} created when you import.');
    }
    if (newSub.isNotEmpty) {
      parts.add('${AdminFormat.plural(newSub.length, 'new subcategory', 'new subcategories')} ${names(newSub)} '
        '${newSub.length == 1 ? 'is' : 'are'} created when you import.');
    }
    return parts.join(' ');
  }

  static String _bullets(List<String> lines) {
    if (lines.length == 1) return lines.first;
    return lines.map((line) => '• $line').join('\n');
  }

  /// Rows can't update the [withoutSku] products without an SKU, so the
  /// file's [creates] new rows add new products.
  static String _withoutSkuMessage(int withoutSku, int creates) {
    var products = withoutSku == 1 ? '1 of your products has' : '$withoutSku of your products have';
    var rows = creates == 1
      ? 'The new row will be added as a new product.'
      : 'The $creates new rows will be added as new products.';
    return "$products no SKU yet, so rows in this file can't update ${withoutSku == 1 ? 'it' : 'them'}. $rows "
      'To update ${withoutSku == 1 ? 'that product' : 'one of those products'} instead, add its SKU in the '
      'product editor first, then choose the file again.';
  }

  /// [warned] importable rows have warnings; [duplicates] of them may add a
  /// product that is already in the catalog.
  static String _warningsMessage(int warned, int duplicates) {
    var check = warned == 1
      ? 'It can still be imported, so check that it is right.'
      : 'They can still be imported, so check that they are right.';
    if (duplicates == warned) {
      return warned == 1
        ? '1 row may duplicate a product you already have. $check'
        : '$warned rows may duplicate products you already have. $check';
    }
    var rows = warned == 1 ? '1 row has a warning' : '$warned rows have warnings';
    if (duplicates == 0) return '$rows. $check';
    return '$rows, and $duplicates of them may duplicate '
      '${duplicates == 1 ? 'a product' : 'products'} you already have. $check';
  }
}

class _FileCard extends StatelessWidget {
  final String fileName;
  final String sheetName;
  final int rowCount;
  final VoidCallback ? onChooseAnotherFile;

  const _FileCard({
    required this.fileName,
    required this.sheetName,
    required this.rowCount,
    required this.onChooseAnotherFile,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    // CSV files have no sheets.
    var showSheet = fileName.toLowerCase().endsWith('.xlsx') && sheetName.trim().isNotEmpty;
    var details = [
      if (showSheet) 'Sheet "${sheetName.trim()}"',
      importRowCount(rowCount),
    ].join(' · ');
    return Card(
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 12, onChooseAnotherFile == null ? 12 : 4, 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: palette.success.withValues(alpha: context.isDarkMode ? 0.22 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.table_chart_outlined, size: 20, color: palette.textPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (onChooseAnotherFile != null)
              Tooltip(
                message: 'Choose another file',
                child: TextButton(
                  onPressed: onChooseAnotherFile,
                  child: const Text('Change'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
