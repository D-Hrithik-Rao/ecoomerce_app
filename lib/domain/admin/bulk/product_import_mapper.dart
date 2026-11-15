import 'dart:convert';

import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

import 'product_import.dart';
import 'product_import_mapping.dart';
import 'product_import_planner.dart';
import 'product_import_values.dart';

/// Plans a file that is not the template with a [ProductImportMapping].
///
/// The file is first turned into a table with the template's columns, one
/// row per product, which [ProductImportPlanner] then checks exactly like a
/// template file (SKU upsert, validation, changes). Per product:
/// - Grouping (mapping.groupBy): rows with the same value in that column
///   (case and spaces ignored), and with groupByColor also the same color,
///   are one product, in the order of their first row. Its row number is the
///   first row's; [ProductImportRow.sourceRows] lists them all.
/// - SKU: without grouping the SKU column (with grouping too, for a row
///   that has no grouping value: it is a product of its own). With grouping
///   it is made from the group's value ([skuFromKey]: "Boys Kurta 7548" ->
///   "BOYS-KURTA-7548"),
///   so it is the same on every upload of the same products, whatever the
///   row order or the sizes added since. When the result would be longer
///   than 64 characters, or two groups of the file would get the same SKU
///   ("T SHIRT" and "T-SHIRT"), a short code made from the group's value is
///   appended ("T-SHIRT-0K3F9QZ").
/// - Cells holding a placeholder ("(NIL)", "NA", "-", see
///   ProductImportValues.isPlaceholder) are empty.
/// - Title, category, gender, description, hidden: the first row's value
///   (a warning when rows of a group differ). Gender and category values go
///   through the mapping's value matches; a field's fixed value is used when
///   the cells are empty or not matched.
/// - Price: the lowest price of the group, with a warning (and
///   [ProductImportRow.priceVaries]) when they differ; the discounted price
///   of that row. Stock: the sum (whole numbers). Sizes and colors: every
///   distinct value in file order (sizes "01" -> "1" with
///   trimLeadingZeros). Images: every distinct link.
/// - Colors that are not a known name get the swatch of a color name they
///   contain ("NAVY BLUE CHECKS" -> navy), or grey with a warning.
class ProductImportMapper {

  /// The swatch of a color with no known name in it.
  static const unknownColorRgb = [158, 158, 158];

  static String _hex(List<int> rgb) =>
    rgb.map((channel) => channel.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  /// The plan for [table] with [mapping], like [ProductImportPlanner.plan].
  static ProductImportPlan plan({
    required SpreadsheetTable table,
    required String fileName,
    required ProductImportMapping mapping,
    required ProductImportContext context,
    required bool updateExisting,
    required String Function() newProductId,
  }) {
    var mapped = map(table, mapping, context.categories);
    var planned = ProductImportPlanner.plan(
      table: mapped.table,
      fileName: fileName,
      context: ProductImportContext(
        categories: [...context.categories, ...mapped.newCategories],
        products: context.products,
      ),
      updateExisting: updateExisting,
      newProductId: newProductId,
    );

    var rows = <ProductImportRow>[];
    for (var row in planned.rows) {
      var info = mapped.products[row.rowNumber];
      if (info == null) {
        rows.add(row);
        continue;
      }
      // A specific matching problem replaces the planner's message on the
      // same column ("Fill in Gender ...").
      var fieldsWithErrors = {for (var issue in info.errors) issue.field};
      var errors = [
        ...info.errors,
        for (var issue in row.errors)
          if (issue.field == null || !fieldsWithErrors.contains(issue.field)) issue,
      ];
      var invalid = errors.isNotEmpty;
      rows.add(ProductImportRow(
        rowNumber: row.rowNumber,
        sku: row.sku,
        title: row.title,
        action: invalid ? ProductImportAction.invalid : row.action,
        draft: invalid ? null : row.draft,
        existing: invalid ? null : row.existing,
        changes: invalid ? const [] : row.changes,
        errors: errors,
        warnings: [...info.warnings, ...row.warnings],
        sourceRows: info.sourceRows.length > 1 ? info.sourceRows : const [],
        priceVaries: info.priceVaries,
      ));
    }
    var used = {
      for (var row in rows)
        if (row.draft != null) ...[
          if (ProductImportCategories.isNew(row.draft!.categoryId)) row.draft!.categoryId,
          if (ProductImportCategories.isNewSub(row.draft!.subcategoryId)) row.draft!.subcategoryId,
        ],
    };
    return ProductImportPlan(
      fileName: fileName,
      sheetName: table.sheetName,
      updateExisting: updateExisting,
      fileErrors: planned.fileErrors,
      notices: [...mapped.notices, ...planned.notices],
      rows: rows,
      sourceRowCount: mapped.sourceRowCount,
      newCategories: [for (var category in mapped.newCategories) if (used.contains(category.categoryId)) category],
    );
  }

  /// What keeps [mapping] from being used for [table]: unmatched required
  /// fields, a missing grouping column, gender or category values without
  /// a match. Empty when the preview can be made.
  static List<String> problems(SpreadsheetTable table, ProductImportMapping mapping, List<CategoryEntity> categories) {
    var problems = <String>[];
    String name(ProductImportField field) => ProductImportColumns.of(field).header;
    bool columnMissing(ImportFieldSource source) =>
      source.hasColumn && ImportColumns.indexOf(table, source.column) == null;

    if (mapping.groups && ImportColumns.indexOf(table, mapping.groupBy) == null) {
      problems.add('Choose the column to group rows by, or turn grouping off.');
    }
    var subcategory = mapping.source(ProductImportField.subcategory);
    if (columnMissing(subcategory)) {
      problems.add('The column "${subcategory.column}" chosen for Subcategory is not in this file.');
    }
    for (var column in ProductImportColumns.requiredColumns) {
      var field = column.field;
      var source = mapping.source(field);
      if (field == ProductImportField.sku && mapping.groups) continue;
      if (columnMissing(source)) {
        problems.add('The column "${source.column}" chosen for ${name(field)} is not in this file.');
      } else if (!source.isSet) {
        problems.add(field == ProductImportField.sku
          ? 'Choose the SKU column, or group rows into products (the SKU is then made from the group).'
          : ProductImportMapping.fixedValueFields.contains(field)
            ? 'Choose a column or a value for ${name(field)}.'
            : 'Choose a column for ${name(field)}.');
      }
    }

    var gender = mapping.source(ProductImportField.gender);
    var genderColumn = ImportColumns.indexOf(table, gender.column);
    if (genderColumn != null && !gender.hasValue) {
      var open = [
        for (var value in ImportColumns.distinctValues(table, genderColumn))
          if (_gender(mapping, value.value) == null) value.value,
      ];
      if (open.isNotEmpty) {
        problems.add('Choose a gender for ${_some(open)}, or a gender for every other value.');
      }
    }
    var category = mapping.source(ProductImportField.category);
    var categoryColumn = ImportColumns.indexOf(table, category.column);
    var fixedCategory = category.hasValue ? ProductImportCategories.resolve(category.value, categories) : null;
    if (category.hasValue && fixedCategory == null) {
      problems.add('The category chosen for every other value no longer exists. Choose another one.');
    }
    if (categoryColumn != null && fixedCategory == null) {
      var open = [
        for (var value in ImportColumns.distinctValues(table, categoryColumn))
          if (_categoryFor(mapping, value.key, categories) == null) value.value,
      ];
      if (open.isNotEmpty) {
        problems.add('Choose a category for ${_some(open)}.');
      }
    }
    return problems;
  }

  /// Products the file makes with [mapping] (rows after grouping).
  static int productCount(SpreadsheetTable table, ProductImportMapping mapping) {
    return _groups(table, mapping).length;
  }

  // ------------------------------------------------------------ Mapping

  /// [table] as template rows, one per product.
  static MappedImport map(SpreadsheetTable table, ProductImportMapping mapping, List<CategoryEntity> categories) {
    var index = {
      for (var field in ProductImportField.values) field: ImportColumns.indexOf(table, mapping.source(field).column),
    };
    var groups = _groups(table, mapping);
    var skipped = table.rows.length - groups.fold<int>(0, (sum, group) => sum + group.rows.length);
    var grouping = mapping.groups && ImportColumns.indexOf(table, mapping.groupBy) != null;

    // SKUs made from the groups: a clash or a cut gets the group's code. A
    // row without a grouping value gets none (it has an error).
    var skus = <_Group, String>{};
    if (grouping) {
      var bases = {for (var group in groups) if (group.key.isNotEmpty) group: skuFromKey(group.display)};
      var uses = <String, int>{};
      for (var sku in bases.values) {
        uses[sku] = (uses[sku] ?? 0) + 1;
      }
      bases.forEach((group, sku) {
        skus[group] = uses[sku]! > 1 ? skuFromKey(group.display, unique: group.key) : sku;
      });
    }

    var newCategories = <String, CategoryEntity>{};
    var products = <int, MappedProductInfo>{};
    var rows = <SpreadsheetRow>[];
    for (var group in groups) {
      var info = MappedProductInfo(sourceRows: [for (var row in group.rows) row.rowNumber]);
      var cells = <ProductImportField, String>{};
      List<String> values(ProductImportField field) => [
        for (var row in group.rows)
          if (ImportColumns.cell(row, index[field]).isNotEmpty) ImportColumns.cell(row, index[field]),
      ];
      String first(ProductImportField field) {
        var all = values(field);
        return all.isEmpty ? '' : all.first;
      }
      String fixed(ProductImportField field) => mapping.source(field).value.trim();
      void differs(ProductImportField field, String what) {
        var distinct = <String>{};
        var shown = <String>[];
        for (var value in values(field)) {
          if (distinct.add(ProductImportValues.looseKey(value))) shown.add(value);
        }
        if (shown.length > 1) {
          info.warnings.add(ProductImportIssue(field, 'The rows of this product have different $what '
            '(${_some(shown.map((v) => '"$v"').toList())}): the first one is used.'));
        }
      }

      if (group.error != null) info.errors.add(ProductImportIssue(null, group.error!));

      // A row without a grouping value keeps the SKU of its SKU column.
      cells[ProductImportField.sku] = grouping && group.key.isNotEmpty ? skus[group]! : first(ProductImportField.sku);
      cells[ProductImportField.title] = first(ProductImportField.title);
      differs(ProductImportField.title, 'titles');

      // Category: matched value, else the fixed one.
      var rawCategory = first(ProductImportField.category);
      String categoryId = '';
      if (rawCategory.isNotEmpty) {
        differs(ProductImportField.category, 'categories');
        var category = _categoryFor(mapping, ProductImportValues.looseKey(rawCategory), categories);
        if (category != null) {
          categoryId = category.categoryId;
        } else if (fixed(ProductImportField.category).isEmpty) {
          info.errors.add(ProductImportIssue(ProductImportField.category, 'Category ${_quote(rawCategory)} is not '
            'matched to a category. Choose one for it in "Match your columns".'));
        }
      }
      if (categoryId.isEmpty && fixed(ProductImportField.category).isNotEmpty) {
        var category = ProductImportCategories.resolve(fixed(ProductImportField.category), categories);
        if (category != null) categoryId = category.categoryId;
      }
      if (ProductImportCategories.isNew(categoryId)) {
        newCategories[categoryId] = CategoryEntity(
          categoryId: categoryId,
          title: ProductImportCategories.newTitle(categoryId),
          image: '',
        );
      }
      cells[ProductImportField.category] = categoryId;

      // Subcategory: the category's subcategory with that name, else a new
      // one under it.
      var rawSubcategory = first(ProductImportField.subcategory);
      var subcategoryId = '';
      if (rawSubcategory.isNotEmpty && categoryId.isNotEmpty) {
        differs(ProductImportField.subcategory, 'subcategories');
        var subcategory = ProductImportCategories.subcategoryFor(rawSubcategory, categoryId, categories);
        if (subcategory != null) {
          subcategoryId = subcategory.categoryId;
          if (ProductImportCategories.isNewSub(subcategoryId)) newCategories[subcategoryId] = subcategory;
        }
      }
      cells[ProductImportField.subcategory] = subcategoryId;

      // Gender: matched value, else the fixed one.
      var rawGender = first(ProductImportField.gender);
      int ? gender;
      if (rawGender.isNotEmpty) {
        differs(ProductImportField.gender, 'genders');
        gender = _gender(mapping, rawGender);
        if (gender == null && fixed(ProductImportField.gender).isEmpty) {
          info.errors.add(ProductImportIssue(ProductImportField.gender, 'Gender ${_quote(rawGender)} is not matched '
            'to ${ProductGender.choices}. Choose one for it in "Match your columns".'));
        }
      }
      gender ??= int.tryParse(fixed(ProductImportField.gender));
      cells[ProductImportField.gender] = gender != null && ProductGender.isValid(gender) ? '$gender' : '';

      _price(group, index, cells, info);
      _stock(group, index, cells, info);

      // Sizes and colors: every distinct value, in file order.
      var sizes = <String>[];
      var seenSizes = <String>{};
      for (var value in values(ProductImportField.sizes)) {
        for (var entry in ProductImportValues.splitList(value)) {
          var size = mapping.trimLeadingZeros ? ProductImportValues.trimLeadingZeros(entry) : entry;
          if (seenSizes.add(size.toLowerCase())) sizes.add(size);
        }
      }
      cells[ProductImportField.sizes] = sizes.isEmpty ? fixed(ProductImportField.sizes) : sizes.join(', ');

      var colors = <String>[];
      var seenColors = <String>{};
      var greys = <String>[];
      var colorValues = values(ProductImportField.colors);
      // The fixed value when the rows have none (e.g. "(NIL)" shades); the
      // admin typed it, so a grey swatch is no surprise there.
      var fixedColors = colorValues.isEmpty && fixed(ProductImportField.colors).isNotEmpty;
      if (fixedColors) colorValues = [fixed(ProductImportField.colors)];
      for (var value in colorValues) {
        for (var entry in ProductImportValues.splitList(value)) {
          if (!seenColors.add(ProductImportValues.looseKey(entry))) continue;
          var (text, known) = _color(entry);
          colors.add(text);
          if (!known && !fixedColors) greys.add(ProductImportValues.titleCase(entry));
        }
      }
      for (var name in greys) {
        info.warnings.add(ProductImportIssue(ProductImportField.colors, 'Color ${_quote(name)} is not a known color '
          'name, so it shows as grey. Set its color in the product editor if needed.'));
      }
      cells[ProductImportField.colors] = colors.join(', ');

      var links = <String>[];
      for (var value in values(ProductImportField.images)) {
        for (var link in ProductImportValues.splitImageLinks(value)) {
          if (!links.contains(link)) links.add(link);
        }
      }
      cells[ProductImportField.images] = links.join(', ');

      cells[ProductImportField.description] = first(ProductImportField.description);
      var hidden = first(ProductImportField.hidden);
      cells[ProductImportField.hidden] = hidden.isEmpty ? fixed(ProductImportField.hidden) : hidden;

      var rowNumber = group.rows.first.rowNumber;
      products[rowNumber] = info;
      rows.add(SpreadsheetRow(
        rowNumber: rowNumber,
        cells: [for (var column in ProductImportColumns.all) cells[column.field] ?? ''],
      ));
    }

    var notices = <String>[];
    var rowCount = table.rows.length - skipped;
    if (grouping && rows.length < rowCount) {
      notices.add('${_count(rowCount, 'row')} were combined into ${_count(rows.length, 'product')}.');
    }
    if (skipped > 0) {
      notices.add(skipped == 1
        ? '1 row was skipped: none of the matched columns has a value in it.'
        : '$skipped rows were skipped: none of the matched columns has a value in them.');
    }

    return MappedImport(
      table: SpreadsheetTable(
        sheetName: table.sheetName,
        headerRowNumber: table.headerRowNumber,
        headers: [for (var column in ProductImportColumns.all) column.header],
        rows: rows,
      ),
      products: products,
      sourceRowCount: table.rows.length,
      notices: notices,
      newCategories: newCategories.values.toList(),
    );
  }

  /// The groups of rows, in the order of their first row. Rows without a
  /// value in any matched column are left out.
  static List<_Group> _groups(SpreadsheetTable table, ProductImportMapping mapping) {
    var columns = <int>{
      for (var field in ProductImportField.values)
        if (ImportColumns.indexOf(table, mapping.source(field).column) case var index?) index,
    };
    var groupColumn = mapping.groups ? ImportColumns.indexOf(table, mapping.groupBy) : null;
    if (groupColumn != null) columns.add(groupColumn);
    var colorColumn = mapping.groupByColor ? ImportColumns.indexOf(table, mapping.source(ProductImportField.colors).column) : null;
    var skuColumn = ImportColumns.indexOf(table, mapping.source(ProductImportField.sku).column);

    var groups = <String, _Group>{};
    var list = <_Group>[];
    for (var row in table.rows) {
      if (!columns.any((index) => ImportColumns.cell(row, index).isNotEmpty)) continue;
      if (groupColumn == null) {
        list.add(_Group('', '', [row]));
        continue;
      }
      var value = ImportColumns.cell(row, groupColumn);
      if (value.isEmpty) {
        // A product of its own, with the SKU column's code when there is one.
        list.add(_Group('', '', [row], error: skuColumn != null ? null : 'Rows are grouped by '
          '"${mapping.groupBy}", but this row has no value there. Choose the SKU column too, so such rows are '
          'imported on their own.'));
        continue;
      }
      var color = colorColumn == null ? '' : ImportColumns.cell(row, colorColumn);
      var key = ProductImportValues.looseKey(color.isEmpty ? value : '$value $color');
      var group = groups[key];
      if (group == null) {
        group = _Group(key, color.isEmpty ? value : '$value $color', [row]);
        groups[key] = group;
        list.add(group);
      } else {
        group.rows.add(row);
      }
    }
    return list;
  }

  static int ? _gender(ProductImportMapping mapping, String value) {
    var code = mapping.genderValues[ProductImportValues.looseKey(value)] ?? ProductImportValues.parseGender(value);
    return code != null && ProductGender.isValid(code) ? code : null;
  }

  static CategoryEntity ? _categoryFor(ProductImportMapping mapping, String key, List<CategoryEntity> categories) {
    var id = mapping.categoryValues[key];
    return id == null ? null : ProductImportCategories.resolve(id, categories);
  }

  /// Lowest price of the group (and that row's discounted price).
  static void _price(
    _Group group,
    Map<ProductImportField, int ?> index,
    Map<ProductImportField, String> cells,
    MappedProductInfo info,
  ) {
    num ? lowest;
    num ? highest;
    SpreadsheetRow ? cheapest;
    String ? firstRaw;
    for (var row in group.rows) {
      var raw = ImportColumns.cell(row, index[ProductImportField.price]);
      if (raw.isEmpty) continue;
      firstRaw ??= raw;
      var price = ProductImportValues.parseNumber(raw, currency: true);
      if (price == null || price <= 0 || ProductImportValues.decimalPlaces(raw, currency: true) > 2) {
        if (group.rows.length > 1) {
          info.warnings.add(ProductImportIssue(ProductImportField.price, 'Price ${_quote(raw)} in row '
            '${row.rowNumber} is not a valid price, so that row was left out of the price.'));
        }
        continue;
      }
      if (lowest == null || price < lowest) {
        lowest = price;
        cheapest = row;
      }
      if (highest == null || price > highest) highest = price;
    }
    if (lowest == null) {
      // The planner explains what is wrong with it.
      cells[ProductImportField.price] = firstRaw ?? '';
      cells[ProductImportField.discountedPrice] = '';
      return;
    }
    cells[ProductImportField.price] = _amount(lowest);
    cells[ProductImportField.discountedPrice] = ImportColumns.cell(cheapest!, index[ProductImportField.discountedPrice]);
    if (highest! > lowest) {
      info.priceVaries = true;
      info.warnings.add(ProductImportIssue(ProductImportField.price, 'Price varies by size '
        '(₹${_amount(lowest)} to ₹${_amount(highest)}): the lowest, ₹${_amount(lowest)}, is used.'));
    }
  }

  /// Sum of the group's stock; an invalid value is passed on for the
  /// planner to report.
  static void _stock(
    _Group group,
    Map<ProductImportField, int ?> index,
    Map<ProductImportField, String> cells,
    MappedProductInfo info,
  ) {
    var total = 0;
    var any = false;
    for (var row in group.rows) {
      var raw = ImportColumns.cell(row, index[ProductImportField.stock]);
      if (raw.isEmpty) continue;
      var number = ProductImportValues.parseNumber(raw);
      if (number == null || number < 0 || number != number.truncate() || ProductImportValues.decimalPlaces(raw) > 2) {
        cells[ProductImportField.stock] = raw;
        if (group.rows.length > 1) {
          info.errors.add(ProductImportIssue(ProductImportField.stock, 'Stock ${_quote(raw)} in row ${row.rowNumber} '
            'is not a whole number of units, e.g. 25.'));
        }
        return;
      }
      total += number.toInt();
      any = true;
    }
    cells[ProductImportField.stock] = any ? '$total' : '';
  }

  /// The Colors entry for [entry], and whether its swatch is known: a known
  /// name or hex code as typed; another name with the swatch of a color
  /// name it contains, or grey.
  /// Every known color with a pattern that finds its name as whole words.
  static final _colorWords = [
    for (var color in ProductImportColors.all)
      (color, RegExp('(^| )${RegExp.escape(ProductImportValues.looseKey(color.$1).replaceAll('-', ' '))}( |\$)')),
  ];

  static (String, bool) _color(String entry) {
    if (ProductImportValues.parseColor(entry) != null || ProductImportValues.hasHexCode(entry)) return (entry, true);
    var name = ProductImportValues.titleCase(entry);
    var words = ProductImportValues.looseKey(entry).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
    (String, List<int>) ? found;
    var foundAt = -1;
    for (var (color, pattern) in _colorWords) {
      var match = pattern.firstMatch(words);
      if (match == null) continue;
      var at = match.start;
      // The color named first; for the same start the longer name ("navy blue").
      if (found == null || at < foundAt || (at == foundAt && color.$1.length > found.$1.length)) {
        found = color;
        foundAt = at;
      }
    }
    var gray = words.contains(RegExp(r'(^| )gray( |$)'));
    if (found == null && gray) found = ProductImportColors.find('Grey');
    return ('$name #${_hex(found?.$2 ?? unknownColorRgb)}', found != null);
  }

  // ---------------------------------------------------------------- SKU

  /// An SKU made from a group's value: upper case, every run of other
  /// characters than letters, digits and . _ / turned into "-" ("Boys Kurta
  /// 7548" -> "BOYS-KURTA-7548"). With [unique] (the group's key), or when
  /// longer than 64 characters, it ends with a 7-character code computed
  /// from the value, so it stays unique and the same on every upload.
  static String skuFromKey(String value, {String ? unique}) {
    var sku = value
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9._/]+'), '-')
      .replaceAll(RegExp(r'^[^A-Z0-9]+'), '')
      .replaceAll(RegExp(r'[-._/]+$'), '');
    const max = ProductDraftValidator.maxSkuLength;
    if (unique == null && sku.isNotEmpty && sku.length <= max) return sku;
    var code = _code(unique ?? ProductImportValues.looseKey(value));
    var room = max - code.length - 1;
    var base = sku.length > room ? sku.substring(0, room).replaceAll(RegExp(r'[-._/]+$'), '') : sku;
    return base.isEmpty ? 'ITEM-$code' : '$base-$code';
  }

  /// 7 characters (0-9, A-Z) from a 32-bit FNV-1a hash of [text].
  static String _code(String text) {
    var hash = 0x811c9dc5;
    for (var byte in utf8.encode(text)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(36).toUpperCase().padLeft(7, '0');
  }
}

/// [ProductImportMapper.map]'s result.
class MappedImport {
  /// The products as template rows (template headers), one per product.
  final SpreadsheetTable table;

  /// Grouping details and matching problems by [table] row number (the
  /// product's first file row).
  final Map<int, MappedProductInfo> products;

  /// Data rows of the file.
  final int sourceRowCount;
  final List<String> notices;

  /// Categories to create (provisional ids).
  final List<CategoryEntity> newCategories;

  const MappedImport({
    required this.table,
    required this.products,
    required this.sourceRowCount,
    required this.notices,
    required this.newCategories,
  });
}

class MappedProductInfo {
  final List<int> sourceRows;
  final List<ProductImportIssue> errors = [];
  final List<ProductImportIssue> warnings = [];
  bool priceVaries = false;

  MappedProductInfo({required this.sourceRows});
}

class _Group {
  /// Loose key of the grouping value(s); '' for an ungrouped row.
  final String key;

  /// The grouping value(s) as the first row has them.
  final String display;
  final List<SpreadsheetRow> rows;
  final String ? error;

  _Group(this.key, this.display, this.rows, {this.error});
}

String _quote(String value) {
  var text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length > 60) text = '${text.substring(0, 57)}…';
  return '"$text"';
}

/// 799 -> "799", 1299.5 -> "1299.50".
String _amount(num value) {
  if (value == value.truncate()) return value.toInt().toString();
  return value.toStringAsFixed(2);
}

String _count(int count, String noun) {
  var text = count.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '$text ${count == 1 ? noun : '${noun}s'}';
}

/// At most 5 values, then "and N more".
String _some(List<String> values) {
  const max = 5;
  if (values.length <= max) return values.join(', ');
  return '${values.take(max).join(', ')} and ${values.length - max} more';
}
