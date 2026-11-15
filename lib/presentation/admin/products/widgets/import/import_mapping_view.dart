import 'dart:math' as math;

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapper.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_values.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

import '../../bloc/product_import_state.dart';
import '../admin_form_theme.dart';

/// Widest the column matching gets on large screens.
const importMappingMaxWidth = 760.0;

/// "Match your columns": a file that is not the template (e.g. an ERP
/// export). The header row, a column (or a fixed value) for every product
/// field, how rows are combined into products, and what each gender and
/// category value of the file means.
class ImportMappingView extends StatelessWidget {
  final ProductImportMappingStep state;
  final ValueChanged<ProductImportMapping> onMappingChanged;
  final void Function(ProductImportField field, String column) onColumnChanged;
  final ValueChanged<int> onHeaderRowChanged;
  final VoidCallback onChooseAnotherFile;

  const ImportMappingView({
    required this.state,
    required this.onMappingChanged,
    required this.onColumnChanged,
    required this.onHeaderRowChanged,
    required this.onChooseAnotherFile,
    super.key
  });

  ProductImportMapping get mapping => state.mapping;
  SpreadsheetTable get table => state.table;
  List<CategoryEntity> get categories => state.storeData.categories;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var sections = <Widget>[
      _intro(context),
      if (state.fromSaved) ...[
        const SizedBox(height: 12),
        const AdminNotice(message: 'Started from the column matching you saved last time. Check what changed in '
          'this file, then preview.'),
      ],
      if (state.savedMappingError != null) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.warning_amber_rounded,
          color: palette.warning,
          message: 'Your saved column matching could not be loaded, so the columns were matched by their names. '
            '(${state.savedMappingError})',
        ),
      ],
      const SizedBox(height: 12),
      _Section(title: 'Header row', child: _headerRow(context)),
      const SizedBox(height: 12),
      _Section(
        title: 'Match your columns',
        subtitle: 'Choose the column of your file for each product field. * = needed for new products.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var column in ProductImportColumns.all) _fieldRow(context, column),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Section(title: 'Combine rows into products', child: _grouping(context)),
      if (_genderColumn != null) ...[
        const SizedBox(height: 12),
        _Section(
          title: 'Gender values',
          subtitle: 'What each value of "${mapping.source(ProductImportField.gender).column}" means.',
          child: _genderValues(context),
        ),
      ],
      if (_categoryColumn != null) ...[
        const SizedBox(height: 12),
        _Section(
          title: 'Category values',
          subtitle: 'The category of each value of "${mapping.source(ProductImportField.category).column}". '
            'New categories are created when you import.',
          child: _categoryValues(context),
        ),
      ],
      if (state.problems.isNotEmpty) ...[
        const SizedBox(height: 12),
        AdminNotice(
          icon: Icons.error_outline_rounded,
          color: palette.danger,
          title: 'Before the preview',
          message: state.problems.length == 1
            ? state.problems.single
            : state.problems.map((problem) => '• $problem').join('\n'),
        ),
      ],
      const SizedBox(height: 24),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        var side = math.max(16.0, (constraints.maxWidth - importMappingMaxWidth) / 2);
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          itemCount: sections.length,
          itemBuilder: (context, index) => sections[index],
        );
      },
    );
  }

  int ? get _genderColumn => ImportColumns.indexOf(table, mapping.source(ProductImportField.gender).column);
  int ? get _categoryColumn => ImportColumns.indexOf(table, mapping.source(ProductImportField.category).column);

  // ---------------------------------------------------------------- Intro

  Widget _intro(BuildContext context) {
    var palette = context.palette;
    var sheet = state.fileName.toLowerCase().endsWith('.xlsx') && table.sheetName.trim().isNotEmpty
      ? 'Sheet "${table.sheetName.trim()}" · '
      : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$sheet${AdminFormat.plural(table.rows.length, 'row')}',
                        style: TextStyle(color: palette.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: onChooseAnotherFile, child: const Text('Change')),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                "This file doesn't use the app's template, for example an export from your billing software. "
                  'Match its columns below. The matching is saved, so your next file with the same columns '
                  'is ready in one tap.',
                style: TextStyle(color: palette.textMuted, fontSize: 14, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------- Header row

  Widget _headerRow(BuildContext context) {
    var palette = context.palette;
    var choices = table.headerRowChoices;
    String describe(SpreadsheetRow row) {
      var cells = row.cells.map((cell) => cell.trim()).where((cell) => cell.isNotEmpty).take(4).join(', ');
      return 'Row ${row.rowNumber}: ${cells.isEmpty ? '(empty)' : cells}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Dropdown<int>(
          key: const Key('mapping-header-row'),
          label: 'The row with the column names',
          value: table.headerRowNumber,
          items: [for (var row in choices) (row.rowNumber, describe(row))],
          onChanged: (row) {
            if (row != null) onHeaderRowChanged(row);
          },
        ),
        const SizedBox(height: 6),
        Text(
          'Rows above it are left out (e.g. a report title).',
          style: TextStyle(color: palette.textMuted, fontSize: 12),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- Fields

  /// Column keys, each once (the first of two columns with the same name).
  List<(String, String)> _columnItems() {
    var seen = <String>{};
    var items = <(String, String)>[('', 'Not in the file')];
    for (var i = 0; i < table.headers.length; i++) {
      var key = ImportColumns.keyOf(table, i);
      if (!seen.add(key.toLowerCase())) continue;
      var sample = ImportColumns.sample(table, i);
      items.add((key, sample.isEmpty ? key : '$key · e.g. ${_short(sample)}'));
    }
    return items;
  }

  Widget _fieldRow(BuildContext context, ProductImportColumn column) {
    var palette = context.palette;
    var field = column.field;
    var source = mapping.source(field);
    var label = column.required ? '${column.header} *' : column.header;
    var children = <Widget>[];

    if (field == ProductImportField.sku && mapping.groups) {
      var example = _groupExample();
      children.add(InputDecorator(
        decoration: InputDecoration(labelText: label, contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12)),
        child: Text(
          example == null
            ? 'Made from the grouping column.'
            : 'Made from the grouping column, e.g. $example',
          style: TextStyle(color: palette.textPrimary, fontSize: 14),
        ),
      ));
      // A row without a grouping value becomes a product of its own.
      var items = _columnItems();
      children.add(const SizedBox(height: 8));
      children.add(_Dropdown<String>(
        key: const Key('mapping-column-sku'),
        label: 'For rows without a grouping value',
        value: items.any((item) => item.$1 == source.column) ? source.column : '',
        items: items,
        onChanged: (column) => onColumnChanged(field, column ?? ''),
      ));
    } else {
      var items = _columnItems();
      var value = items.any((item) => item.$1 == source.column) ? source.column : '';
      children.add(_Dropdown<String>(
        key: Key('mapping-column-${field.name}'),
        label: label,
        value: value,
        items: items,
        onChanged: (column) => onColumnChanged(field, column ?? ''),
      ));
    }

    if (field == ProductImportField.subcategory && source.hasColumn) {
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Text(
          'Each value becomes a subcategory of the product\'s category. New subcategories are created when '
            'you import.',
          style: TextStyle(color: palette.textMuted, fontSize: 12),
        ),
      ));
    }

    if (ProductImportMapping.fixedValueFields.contains(field)) {
      var fixedLabel = source.hasColumn ? 'When the cell is empty or not matched' : 'For every product';
      children.add(const SizedBox(height: 8));
      switch (field) {
        case ProductImportField.gender:
          var genders = <(String, String)>[
            ('', source.hasColumn ? 'None (the row is an error)' : 'None'),
            for (var code in ProductGender.values) ('$code', ProductGender.label(code)),
          ];
          children.add(_Dropdown<String>(
            key: const Key('mapping-value-gender'),
            label: fixedLabel,
            value: genders.any((item) => item.$1 == source.value.trim()) ? source.value.trim() : '',
            items: genders,
            onChanged: (value) => onMappingChanged(mapping.withSource(field, source.copyWith(value: value ?? ''))),
          ));
        case ProductImportField.category:
          var resolved = ProductImportCategories.resolve(source.value, categories);
          var options = _uniqueCategories();
          children.add(_Dropdown<String>(
            key: const Key('mapping-value-category'),
            label: fixedLabel,
            value: resolved != null && options.any((c) => c.categoryId == resolved.categoryId) ? resolved.categoryId : '',
            items: [
              ('', source.hasColumn ? 'None (the row is an error)' : 'None'),
              for (var category in options) (category.categoryId, category.title),
            ],
            onChanged: (value) => onMappingChanged(mapping.withSource(field, source.copyWith(value: value ?? ''))),
          ));
        case ProductImportField.hidden:
          children.add(_Dropdown<String>(
            key: const Key('mapping-value-hidden'),
            label: fixedLabel,
            value: switch (source.value.toLowerCase()) { 'yes' => 'Yes', 'no' => 'No', _ => '' },
            items: const [('', 'Not set (shown in the store)'), ('No', 'Shown in the store'), ('Yes', 'Hidden')],
            onChanged: (value) => onMappingChanged(mapping.withSource(field, source.copyWith(value: value ?? ''))),
          ));
        default:
          children.add(_ValueField(
            key: Key('mapping-value-${field.name}'),
            label: fixedLabel,
            hint: field == ProductImportField.sizes ? 'e.g. Free size' : 'e.g. Multicolor #9E9E9E',
            value: source.value,
            onChanged: (value) => onMappingChanged(mapping.withSource(field, source.copyWith(value: value))),
          ));
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  /// Top-level categories, each once (a Category value names one of them).
  List<CategoryEntity> _uniqueCategories() {
    var seen = <String>{};
    return [for (var category in CategoryTree.topLevel(categories)) if (seen.add(category.categoryId)) category];
  }

  /// The SKU the first group gets, e.g. "DEMO-KURTA-101".
  String ? _groupExample() {
    var index = ImportColumns.indexOf(table, mapping.groupBy);
    if (index == null) return null;
    var sample = ImportColumns.sample(table, index);
    return sample.isEmpty ? null : ProductImportMapper.skuFromKey(sample);
  }

  // ------------------------------------------------------------- Grouping

  Widget _grouping(BuildContext context) {
    var palette = context.palette;
    var rows = table.rows.length;
    var products = state.productCount;
    var colorColumn = mapping.source(ProductImportField.colors).hasColumn;
    var items = _columnItems().where((item) => item.$1.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('mapping-group-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text('One product for several rows',
            style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600)),
          subtitle: Text(
            'For files with one row per size and color: rows with the same name become one product with all '
              'their sizes and colors.',
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
          value: mapping.groups,
          onChanged: (on) {
            var column = on ? (mapping.source(ProductImportField.title).column.isNotEmpty
                ? mapping.source(ProductImportField.title).column
                : (items.isEmpty ? '' : items.first.$1))
              : '';
            onMappingChanged(mapping.copyWith(groupBy: column));
          },
        ),
        if (mapping.groups) ...[
          const SizedBox(height: 4),
          _Dropdown<String>(
            key: const Key('mapping-group-column'),
            label: 'Rows with the same value in',
            value: items.any((item) => item.$1 == mapping.groupBy) ? mapping.groupBy : null,
            items: items,
            onChanged: (column) {
              if (column != null) onMappingChanged(mapping.copyWith(groupBy: column));
            },
          ),
          CheckboxListTile(
            key: const Key('mapping-group-color'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('A separate product for each color', style: TextStyle(color: palette.textPrimary)),
            subtitle: colorColumn
              ? null
              : Text('Choose the Colors column first.', style: TextStyle(color: palette.textMuted, fontSize: 12)),
            value: mapping.groupByColor,
            onChanged: colorColumn ? (on) => onMappingChanged(mapping.copyWith(groupByColor: on ?? false)) : null,
          ),
          Text(
            'Each product gets every size and color of its rows and the lowest price (the preview shows '
              'which prices vary by size). Its SKU is made from the grouping value, so the next upload updates '
              'the same products.',
            style: TextStyle(color: palette.textMuted, fontSize: 12, height: 1.35),
          ),
        ],
        CheckboxListTile(
          key: const Key('mapping-trim-zeros'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('Remove leading zeros from sizes ("01" becomes "1")',
            style: TextStyle(color: palette.textPrimary)),
          value: mapping.trimLeadingZeros,
          onChanged: (on) => onMappingChanged(mapping.copyWith(trimLeadingZeros: on ?? false)),
        ),
        const SizedBox(height: 4),
        Text(
          '${AdminFormat.plural(rows, 'row')} → ${AdminFormat.plural(products, 'product')}',
          key: const Key('mapping-product-count'),
          style: TextStyle(color: palette.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- Values

  Widget _genderValues(BuildContext context) {
    var values = ImportColumns.distinctValues(table, _genderColumn!);
    if (values.isEmpty) return const _Empty('This column has no values.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var value in values)
          _ValueRow(
            value: value,
            child: _Dropdown<int>(
              key: Key('mapping-gender-${value.key}'),
              label: 'Gender',
              value: mapping.genderValues[value.key],
              hint: 'Choose',
              items: [for (var code in ProductGender.values) (code, ProductGender.label(code))],
              onChanged: (code) => onMappingChanged(mapping.withGenderValue(value.key, code)),
            ),
          ),
      ],
    );
  }

  Widget _categoryValues(BuildContext context) {
    var values = ImportColumns.distinctValues(table, _categoryColumn!);
    if (values.isEmpty) return const _Empty('This column has no values.');
    var existing = _uniqueCategories();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var value in values)
          _ValueRow(
            value: value,
            child: Builder(builder: (context) {
              var newId = ProductImportCategories.newId(_title(value.value));
              var chosen = mapping.categoryValues[value.key];
              var items = <(String, String)>[
                (newId, 'New category "${_title(value.value)}"'),
                for (var category in existing) (category.categoryId, category.title),
              ];
              if (chosen != null && !items.any((item) => item.$1 == chosen)) {
                var resolved = ProductImportCategories.resolve(chosen, categories);
                if (resolved != null) {
                  items.insert(0, (chosen, ProductImportCategories.isNew(resolved.categoryId)
                    ? 'New category "${resolved.title}"'
                    : resolved.title));
                }
              }
              return _Dropdown<String>(
                key: Key('mapping-category-${value.key}'),
                label: 'Category',
                value: items.any((item) => item.$1 == chosen) ? chosen : null,
                hint: 'Choose',
                items: items,
                onChanged: (id) => onMappingChanged(mapping.withCategoryValue(value.key, id)),
              );
            }),
          ),
      ],
    );
  }

  /// New category names: "KURTA SETS" -> "Kurta Sets".
  static String _title(String value) => ProductImportValues.titleCase(value);

  static String _short(String text) => text.length > 24 ? '${text.substring(0, 23)}…' : text;
}

/// A card with a title (and an optional line under it).
class _Section extends StatelessWidget {
  final String title;
  final String ? subtitle;
  final Widget child;

  const _Section({required this.title, this.subtitle, required this.child});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: TextStyle(color: palette.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: TextStyle(color: palette.textMuted, fontSize: 13, height: 1.35)),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// A file value with its row count, and how it is matched.
class _ValueRow extends StatelessWidget {
  final ImportValueCount value;
  final Widget child;

  const _ValueRow({required this.value, required this.child});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var label = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value.value, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600)),
              Text(AdminFormat.plural(value.count, 'row'), style: TextStyle(color: palette.textMuted, fontSize: 12)),
            ],
          );
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, const SizedBox(height: 6), child],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: label),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: child),
            ],
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;

  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: context.palette.textMuted, fontSize: 13));
}

/// A labelled drop-down in the style of the product editor.
class _Dropdown<T> extends StatelessWidget {
  final String label;
  final T ? value;
  final List<(T, String)> items;
  final ValueChanged<T ?> onChanged;
  final String ? hint;

  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return InputDecorator(
      decoration: InputDecoration(labelText: label, contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          hint: hint == null ? null : Text(hint!, style: TextStyle(color: palette.hint)),
          dropdownColor: adminMenuColor(context),
          borderRadius: BorderRadius.circular(10),
          iconEnabledColor: palette.icon,
          style: context.textTheme.titleMedium?.copyWith(color: palette.textPrimary, fontSize: 15),
          items: [
            for (var (itemValue, text) in items)
              DropdownMenuItem<T>(
                value: itemValue,
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// A fixed text value (sizes, colors) that follows the mapping.
class _ValueField extends StatefulWidget {
  final String label;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  const _ValueField({
    required this.label,
    required this.hint,
    required this.value,
    required this.onChanged,
    super.key
  });

  @override
  State<_ValueField> createState() => _ValueFieldState();
}

class _ValueFieldState extends State<_ValueField> {
  late final TextEditingController _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _ValueField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      style: TextStyle(color: context.palette.textPrimary),
      decoration: InputDecoration(labelText: widget.label, hintText: widget.hint),
      onChanged: widget.onChanged,
    );
  }
}
