import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../../helpers/import_display.dart';
import '../../helpers/product_filters.dart';
import '../admin_form_theme.dart';
import '../../../widgets/admin_network_image.dart';
import '../product_badges.dart';
import 'import_row_tile.dart';

/// Opens the details of a preview row in a bottom sheet: what will be saved
/// (or, for a row with errors, what the file contains).
Future<void> showImportRowDetails(
  BuildContext context, {
  required ProductImportRow row,
  required SpreadsheetTable table,
  required ProductImportContext storeData,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: adminMenuColor(context),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => ImportRowDetails(
        row: row,
        table: table,
        storeData: storeData,
        controller: controller,
      ),
    ),
  );
}

class ImportRowDetails extends StatelessWidget {
  final ProductImportRow row;
  final SpreadsheetTable table;
  final ProductImportContext storeData;
  final ScrollController ? controller;

  const ImportRowDetails({
    required this.row,
    required this.table,
    required this.storeData,
    this.controller,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var draft = row.draft;
    var existing = row.existing;
    var title = row.title.trim().isEmpty ? 'No title' : row.title.trim();
    var sku = row.sku.trim().isEmpty ? 'no SKU' : 'SKU ${row.sku.trim()}';

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ImportActionBadge(action: row.action),
          ],
        ),
        const SizedBox(height: 4),
        Text('${importRowLabel(row)} · $sku', style: TextStyle(color: palette.textMuted, fontSize: 13)),
        if (row.sourceRows.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Made from ${row.sourceRows.length} rows of the file: ${_rowList(row.sourceRows)}.',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ),
        for (var error in row.errors) ImportIssueLine(issue: error, isError: true),
        for (var warning in row.warnings) ImportIssueLine(issue: warning, isError: false),
        // What an update changes comes first, then the product as it will be saved.
        if (row.action == ProductImportAction.update && existing != null && draft != null && row.changes.isNotEmpty)
          _Block(
            title: 'Changes',
            child: _Changes(
              fields: row.changes,
              before: ProductDraft.fromEntity(existing),
              after: draft,
              storeData: storeData,
            ),
          ),
        if (draft != null) ..._product(context, draft),
        if (draft == null) _Block(title: 'In the file', child: _FileCells(row: row, table: table)),
      ],
    );
  }

  /// "4, 5, 6", at most 12 numbers.
  static String _rowList(List<int> rows) {
    if (rows.length <= 12) return rows.join(', ');
    return '${rows.take(12).join(', ')}, …';
  }

  List<Widget> _product(BuildContext context, ProductDraft draft) {
    var palette = context.palette;
    var discounted = draft.discountedPrice > 0 && draft.discountedPrice < draft.price;
    var category = importCategoryTitle(draft.categoryId, storeData.categories);
    if (draft.subcategoryId.trim().isNotEmpty) {
      category = '$category › ${importCategoryTitle(draft.subcategoryId, storeData.categories)}';
    }
    var gender = genderLabel(draft.gender);
    var description = draft.description.trim();
    return [
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminNetworkImage(
            url: draft.images.isEmpty ? '' : ImageDisplayHelper.generateProductImageURL(draft.images.first.trim()),
            width: 88,
            height: 88,
            dimmed: draft.archived,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      AdminFormat.currency(discounted ? draft.discountedPrice : draft.price),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (discounted)
                      Text(
                        AdminFormat.currency(draft.price),
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 13,
                          decoration: TextDecoration.lineThrough,
                          decorationColor: palette.textMuted,
                        ),
                      ),
                  ],
                ),
                if (!discounted) ...[
                  const SizedBox(height: 2),
                  Text('No discount', style: TextStyle(color: palette.textMuted, fontSize: 13)),
                ],
                const SizedBox(height: 4),
                Text(
                  // "Shoes · Men", but only "Men" for the Men category.
                  [category, if (category.toLowerCase() != gender.toLowerCase()) gender].join(' · '),
                  style: TextStyle(color: palette.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StockBadge(stock: draft.stock),
                    if (draft.archived) StatusPill(label: 'Hidden from store', color: palette.iconMuted),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      _Block(
        title: 'Sizes',
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var size in draft.sizes) _SizeChip(label: size),
          ],
        ),
      ),
      _Block(
        title: 'Colors',
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          children: [
            for (var color in draft.colors)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ColorSwatchDot(rgb: color.rgb, size: 20),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      color.title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.textPrimary, fontSize: 13),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      _Block(
        title: 'Images',
        child: Text(
          draft.images.length > 1
            ? '${AdminFormat.plural(draft.images.length, 'image')}. The first one is the main photo.'
            : AdminFormat.plural(draft.images.length, 'image'),
          style: TextStyle(color: palette.textPrimary, fontSize: 13),
        ),
      ),
      _Block(
        title: 'Description',
        child: Text(
          description.isEmpty ? 'No description' : description,
          style: TextStyle(
            color: description.isEmpty ? palette.textMuted : palette.textPrimary,
            fontSize: 13,
            height: 1.35,
          ),
        ),
      ),
    ];
  }
}

/// Section of the details sheet.
class _Block extends StatelessWidget {
  final String title;
  final Widget child;

  const _Block({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _SizeChip extends StatelessWidget {
  final String label;

  const _SizeChip({required this.label});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border),
      ),
      child: Text(label, style: TextStyle(color: palette.textPrimary, fontSize: 13)),
    );
  }
}

/// "Price: ₹799.00, was ₹999.00" for each changed column of an update.
class _Changes extends StatelessWidget {
  final List<ProductImportField> fields;
  final ProductDraft before;
  final ProductDraft after;
  final ProductImportContext storeData;

  const _Changes({
    required this.fields,
    required this.before,
    required this.after,
    required this.storeData,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var categories = storeData.categories;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var field in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${importColumnName(field)}: ',
                    style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: importFieldValue(field, after, categories),
                    style: TextStyle(color: palette.textPrimary),
                  ),
                  TextSpan(
                    text: field == ProductImportField.images &&
                        before.images.length == after.images.length
                      ? ' (new links)'
                      : ', was ${importFieldValue(field, before, categories)}',
                    style: TextStyle(color: palette.textMuted),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
      ],
    );
  }
}

/// The non-empty cells of a row as typed in the file.
class _FileCells extends StatelessWidget {
  final ProductImportRow row;
  final SpreadsheetTable table;

  const _FileCells({required this.row, required this.table});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var source = table.rows.where((candidate) => candidate.rowNumber == row.rowNumber);
    var cells = <(String, String)>[];
    if (source.isNotEmpty) {
      var values = source.first.cells;
      for (var i = 0; i < values.length && i < table.headers.length; i++) {
        var header = table.headers[i].trim();
        var value = values[i].trim();
        if (value.isEmpty) continue;
        // A column without a name by its letter, as the preview's notice names it.
        cells.add((header.isEmpty ? 'Column ${ProductImportColumns.letters(i)}' : header, value));
      }
    }
    if (cells.isEmpty) {
      return Text('This row is empty.', style: TextStyle(color: palette.textMuted, fontSize: 13));
    }
    return Column(
      children: [
        for (var (header, value) in cells) AdminInfoRow(label: header, value: value),
      ],
    );
  }
}
