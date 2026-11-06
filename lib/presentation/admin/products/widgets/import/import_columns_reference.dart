import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_values.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../admin_form_theme.dart';

/// What each column of the bulk upload file means, generated from
/// [ProductImportColumns.all], with the color names that need no hex code
/// ([ProductImportColors.names]). Collapsible on phones, where it would push
/// the "Choose file" step far down.
class ImportColumnsReference extends StatefulWidget {
  final bool collapsible;
  final bool initiallyExpanded;

  const ImportColumnsReference({
    this.collapsible = true,
    this.initiallyExpanded = false,
    super.key
  });

  @override
  State<ImportColumnsReference> createState() => _ImportColumnsReferenceState();
}

class _ImportColumnsReferenceState extends State<ImportColumnsReference> {
  late bool _expanded = widget.initiallyExpanded || !widget.collapsible;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var columns = ProductImportColumns.all;
    var required = ProductImportColumns.requiredColumns.length;
    var expanded = _expanded || !widget.collapsible;

    Widget header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Columns',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${columns.length} columns · $required required for new products',
                  style: TextStyle(color: palette.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          if (widget.collapsible)
            Icon(
              expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: palette.icon,
            ),
        ],
      ),
    );
    if (widget.collapsible) {
      header = Semantics(
        button: true,
        expanded: expanded,
        child: InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: header,
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: !expanded
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AdminHint(
                        'Required columns must be filled in for new products. In a row that updates an '
                          'existing product, an empty cell keeps the current value. Columns can be in any order.',
                        icon: Icons.info_outline_rounded,
                      ),
                      const SizedBox(height: 8),
                      for (var i = 0; i < columns.length; i++) ...[
                        if (i > 0) const Divider(),
                        _ColumnRow(column: columns[i]),
                      ],
                    ],
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _ColumnRow extends StatelessWidget {
  final ProductImportColumn column;

  const _ColumnRow({required this.column});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                column.header,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              column.required
                ? StatusPill(label: 'Required', color: palette.primary)
                : StatusPill(label: 'Optional', color: palette.textMuted),
            ],
          ),
          const SizedBox(height: 4),
          Text(column.help, style: TextStyle(color: palette.textMuted, fontSize: 13)),
          if (column.field == ProductImportField.colors) ...[
            const SizedBox(height: 4),
            Text(
              'Names you can use without a hex code: ${ProductImportColors.names.join(', ')}.',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Example: ', style: TextStyle(color: palette.textMuted)),
                TextSpan(text: column.example, style: TextStyle(color: palette.textPrimary)),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}
