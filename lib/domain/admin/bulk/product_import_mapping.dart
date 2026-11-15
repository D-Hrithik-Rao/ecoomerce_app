import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

import 'product_import.dart';
import 'product_import_values.dart';

// Column matching for files that are not the app's template, typically an
// ERP export: which file column (or fixed value) gives each product field,
// how file values map to genders and categories, and how rows are grouped
// into products (one row per size and color in the file, one product with
// sizes[] and colors[] in the store). Saved per business in
// `Businesses/{bid}/Settings/importMapping` (MULTI_BUSINESS_SPEC.md §3.2),
// so the next file with the same layout imports in one click.

/// Where one product field comes from.
class ImportFieldSource {
  /// The file column ([ImportColumns.keyOf]), or '' when the file has none.
  final String column;

  /// Used for every product when [column] is '', and for a product whose
  /// cells are empty or (gender, category) not matched otherwise. Gender: a
  /// [ProductGender] code as text ("3"); category: a category id or a
  /// [ProductImportCategories.newId]; other fields: text as the template
  /// takes it (e.g. "Free size").
  final String value;

  const ImportFieldSource({this.column = '', this.value = ''});

  static const none = ImportFieldSource();

  bool get hasColumn => column.isNotEmpty;
  bool get hasValue => value.trim().isNotEmpty;
  bool get isSet => hasColumn || hasValue;

  ImportFieldSource copyWith({String ? column, String ? value}) =>
    ImportFieldSource(column: column ?? this.column, value: value ?? this.value);

  @override
  bool operator ==(Object other) => other is ImportFieldSource && other.column == column && other.value == value;

  @override
  int get hashCode => Object.hash(column, value);
}

/// Categories a column matching creates: their id stays provisional
/// ([newId]) until the import creates them.
class ProductImportCategories {
  static const newPrefix = '+new:';

  /// Provisional id of a category the import will create with [title]. The
  /// prefix can not occur in a real id (those are lower-case slugs).
  static String newId(String title) => '$newPrefix${ProductImportValues.collapseSpaces(title)}';

  static bool isNew(String categoryId) => categoryId.startsWith(newPrefix);

  /// The title of a [newId].
  static String newTitle(String categoryId) => categoryId.substring(newPrefix.length);

  /// The top-level category [categoryId] names in [categories]: an existing
  /// one, or a new one (provisional, see [newId]), whose title may match an
  /// existing category by now. Null for an id that is not there (e.g.
  /// deleted) or that is a subcategory now.
  static CategoryEntity ? resolve(String categoryId, List<CategoryEntity> categories) {
    var topLevel = CategoryTree.topLevel(categories);
    if (isNew(categoryId)) {
      var title = newTitle(categoryId);
      if (title.trim().isEmpty) return null;
      var key = ProductImportValues.looseKey(title);
      for (var category in topLevel) {
        if (ProductImportValues.looseKey(category.title) == key) return category;
      }
      return CategoryEntity(categoryId: categoryId, title: title, image: '');
    }
    for (var category in topLevel) {
      if (category.categoryId == categoryId) return category;
    }
    return null;
  }

  static const newSubPrefix = '+newsub:';
  static const _subSeparator = '\u001F';

  /// Provisional id of a subcategory the import will create with [title]
  /// under [parentId] (an existing category or a [newId]).
  static String newSubId(String parentId, String title) =>
    '$newSubPrefix$parentId$_subSeparator${ProductImportValues.collapseSpaces(title)}';

  static bool isNewSub(String categoryId) => categoryId.startsWith(newSubPrefix);

  /// The parent id of a [newSubId].
  static String newSubParent(String categoryId) {
    var rest = categoryId.substring(newSubPrefix.length);
    var cut = rest.lastIndexOf(_subSeparator);
    return cut < 0 ? '' : rest.substring(0, cut);
  }

  /// The title of a [newSubId].
  static String newSubTitle(String categoryId) {
    var rest = categoryId.substring(newSubPrefix.length);
    return rest.substring(rest.lastIndexOf(_subSeparator) + 1);
  }

  /// The subcategory of [parentId] for the file value [value]: an existing
  /// one with that title or id (case and spaces ignored), else a new one
  /// (provisional, see [newSubId]). Empty for an empty value or parent.
  static CategoryEntity ? subcategoryFor(String value, String parentId, List<CategoryEntity> categories) {
    var title = ProductImportValues.titleCase(value);
    if (title.isEmpty || parentId.trim().isEmpty) return null;
    var key = ProductImportValues.looseKey(value);
    for (var category in CategoryTree.childrenOf(parentId, categories)) {
      if (ProductImportValues.looseKey(category.title) == key ||
          ProductImportValues.looseKey(category.categoryId) == key) {
        return category;
      }
    }
    return CategoryEntity(categoryId: newSubId(parentId, title), title: title, image: '', parentId: parentId);
  }
}

/// Column names of a table as a mapping refers to them.
class ImportColumns {
  /// The header of column [index]; "Column O" when it has no name, and
  /// "NAME (column E)" when a column further left has the same name, so
  /// every column has its own key.
  static String keyOf(SpreadsheetTable table, int index) {
    var header = index < table.headers.length ? table.headers[index].trim() : '';
    var letters = ProductImportColumns.letters(index);
    if (header.isEmpty) return 'Column $letters';
    var key = ProductImportValues.looseKey(header);
    for (var i = 0; i < index && i < table.headers.length; i++) {
      if (ProductImportValues.looseKey(table.headers[i]) == key) return '$header (column $letters)';
    }
    return header;
  }

  static List<String> keys(SpreadsheetTable table) =>
    [for (var i = 0; i < table.headers.length; i++) keyOf(table, i)];

  /// Index of the column named [key] (case and spaces ignored; the first
  /// one when two columns have the same name), or null.
  static int ? indexOf(SpreadsheetTable table, String key) {
    if (key.trim().isEmpty) return null;
    var wanted = ProductImportValues.looseKey(key);
    for (var i = 0; i < table.headers.length; i++) {
      if (ProductImportValues.looseKey(keyOf(table, i)) == wanted) return i;
    }
    return null;
  }

  /// The trimmed cell, '' for a missing cell or a placeholder ("(NIL)", "NA").
  static String cell(SpreadsheetRow row, int ? index) {
    if (index == null || index >= row.cells.length) return '';
    var value = row.cells[index].trim();
    return ProductImportValues.isPlaceholder(value) ? '' : value;
  }

  /// The first real value of column [index], e.g. to show next to its name.
  static String sample(SpreadsheetTable table, int index) {
    for (var row in table.rows) {
      var value = cell(row, index);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  /// Every value of column [index] (placeholders left out), most used first.
  static List<ImportValueCount> distinctValues(SpreadsheetTable table, int index) {
    var counts = <String, ImportValueCount>{};
    for (var row in table.rows) {
      var value = cell(row, index);
      if (value.isEmpty) continue;
      var key = ProductImportValues.looseKey(value);
      var current = counts[key];
      counts[key] = current == null
        ? ImportValueCount(key: key, value: ProductImportValues.collapseSpaces(value), count: 1)
        : ImportValueCount(key: key, value: current.value, count: current.count + 1);
    }
    var list = counts.values.toList();
    // Stable: equal counts keep the file order.
    var order = {for (var i = 0; i < list.length; i++) list[i].key: i};
    list.sort((a, b) => a.count != b.count ? b.count.compareTo(a.count) : order[a.key]!.compareTo(order[b.key]!));
    return list;
  }
}

/// A value of a column and how many rows have it.
class ImportValueCount {
  /// [ProductImportValues.looseKey] of [value]: how mappings store it.
  final String key;
  final String value;
  final int count;

  const ImportValueCount({required this.key, required this.value, required this.count});
}

/// How a file that is not the template becomes products.
class ProductImportMapping {
  static const currentVersion = 1;

  /// Fields that can take a fixed value (for every product, or when the
  /// matched column is empty).
  static const fixedValueFields = {
    ProductImportField.category,
    ProductImportField.gender,
    ProductImportField.sizes,
    ProductImportField.colors,
    ProductImportField.hidden,
  };

  /// Limits of the saved document (firestore.rules validImportMapping):
  /// counts, the length of one text, and total lengths.
  static const maxHeaders = 300;
  static const maxTextLength = 200;
  static const maxGenderValues = 200;
  static const maxCategoryValues = 500;
  static const maxHeaderChars = 30000;
  static const maxGenderKeyChars = 20000;
  static const maxCategoryChars = 50000;

  /// Joins the header cells in the saved `headers` text (unit separator).
  static const headerSeparator = '\u001f';

  /// Row number (1-based) of the header row the mapping was made with.
  final int headerRow;

  /// The header cells it was made for: a file with the same headers uses
  /// it without asking ([matchesLayout]).
  final List<String> headers;
  final Map<ProductImportField, ImportFieldSource> fields;

  /// Rows with the same value in this column become one product ('' = one
  /// product per row).
  final String groupBy;

  /// With [groupBy]: rows of another color (the [ProductImportField.colors]
  /// column) become another product.
  final bool groupByColor;

  /// Sizes "01", "007" are saved as "1", "7".
  final bool trimLeadingZeros;

  /// File value ([ImportValueCount.key]) -> [ProductGender] code.
  final Map<String, int> genderValues;

  /// File value ([ImportValueCount.key]) -> category id, or a
  /// [ProductImportCategories.newId].
  final Map<String, String> categoryValues;

  const ProductImportMapping({
    required this.headerRow,
    required this.headers,
    this.fields = const {},
    this.groupBy = '',
    this.groupByColor = false,
    this.trimLeadingZeros = false,
    this.genderValues = const {},
    this.categoryValues = const {},
  });

  ImportFieldSource source(ProductImportField field) => fields[field] ?? ImportFieldSource.none;

  bool get groups => groupBy.isNotEmpty;

  ProductImportMapping copyWith({
    int ? headerRow,
    List<String> ? headers,
    Map<ProductImportField, ImportFieldSource> ? fields,
    String ? groupBy,
    bool ? groupByColor,
    bool ? trimLeadingZeros,
    Map<String, int> ? genderValues,
    Map<String, String> ? categoryValues,
  }) {
    return ProductImportMapping(
      headerRow: headerRow ?? this.headerRow,
      headers: headers ?? this.headers,
      fields: fields ?? this.fields,
      groupBy: groupBy ?? this.groupBy,
      groupByColor: groupByColor ?? this.groupByColor,
      trimLeadingZeros: trimLeadingZeros ?? this.trimLeadingZeros,
      genderValues: genderValues ?? this.genderValues,
      categoryValues: categoryValues ?? this.categoryValues,
    );
  }

  ProductImportMapping withSource(ProductImportField field, ImportFieldSource source) =>
    copyWith(fields: {...fields, field: source});

  /// [code] null removes the value's match.
  ProductImportMapping withGenderValue(String key, int ? code) {
    var values = {...genderValues};
    code == null ? values.remove(key) : values[key] = code;
    return copyWith(genderValues: values);
  }

  /// [categoryId] null removes the value's match.
  ProductImportMapping withCategoryValue(String key, String ? categoryId) {
    var values = {...categoryValues};
    categoryId == null ? values.remove(key) : values[key] = categoryId;
    return copyWith(categoryValues: values);
  }

  /// New categories are replaced by the categories created for them
  /// ([ProductImportResult.createdCategories]), so the next import uses
  /// them instead of creating them again.
  ProductImportMapping withCreatedCategories(Map<String, CategoryEntity> created) {
    if (created.isEmpty) return this;
    String resolve(String id) => created[id]?.categoryId ?? id;
    var fixed = source(ProductImportField.category);
    return copyWith(
      categoryValues: {for (var entry in categoryValues.entries) entry.key: resolve(entry.value)},
      fields: {...fields, ProductImportField.category: fixed.copyWith(value: resolve(fixed.value))},
    );
  }

  /// Whether [table] has the layout this mapping was made for: the same
  /// header row and header cells (case and spaces ignored).
  bool matchesLayout(SpreadsheetTable table) {
    if (table.headerRowNumber != headerRow) return false;
    var mine = _layout(headers);
    var theirs = _layout(table.headers);
    if (mine.length != theirs.length) return false;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  static List<String> _layout(List<String> headers) {
    var keys = [for (var header in headers) ProductImportValues.looseKey(header)];
    while (keys.isNotEmpty && keys.last.isEmpty) {
      keys.removeLast();
    }
    return keys;
  }

  // ------------------------------------------------------------ Firestore

  /// Field names in the saved document.
  static String fieldKey(ProductImportField field) => field.name;

  /// The saved document without its `updatedAt` / `updatedBy` stamp, in the
  /// shape firestore.rules (validImportMapping) accepts: `columns` (field ->
  /// column) and `fixedValues` (field -> fixed value) are flat maps of
  /// texts, which the rules can check cheaply. Texts are cut to
  /// [maxTextLength]; [headers] and the value maps to their limits.
  Map<String, dynamic> toMap() {
    String cut(String text) => text.length > maxTextLength ? text.substring(0, maxTextLength) : text;
    // Entries beyond a total length are left out (the next upload asks again).
    var headerChars = 0;
    var savedHeaders = <String>[];
    for (var header in headers.take(maxHeaders)) {
      var text = cut(header);
      if ((headerChars += text.length) > maxHeaderChars) break;
      savedHeaders.add(text);
    }
    var genderChars = 0;
    var genders = <String, int>{};
    for (var entry in genderValues.entries.take(maxGenderValues)) {
      var key = cut(entry.key);
      if (!_storableKey(key) || !ProductGender.isValid(entry.value)) continue;
      if ((genderChars += key.length) > maxGenderKeyChars) break;
      genders[key] = entry.value;
    }
    var keyChars = 0;
    var valueChars = 0;
    var categories = <String, String>{};
    for (var entry in categoryValues.entries.take(maxCategoryValues)) {
      var key = cut(entry.key);
      var value = cut(entry.value);
      if (!_storableKey(key) || value.isEmpty) continue;
      keyChars += key.length;
      valueChars += value.length;
      if (keyChars > maxCategoryChars || valueChars > maxCategoryChars) break;
      categories[key] = value;
    }
    return {
      'version': currentVersion,
      'headerRow': headerRow,
      // One text, which the rules can check exactly (cells of an .xlsx can
      // not hold U+001F).
      'headers': savedHeaders.join(headerSeparator),
      'columns': {
        for (var entry in fields.entries)
          if (entry.value.hasColumn) fieldKey(entry.key): cut(entry.value.column),
      },
      'fixedValues': {
        for (var entry in fields.entries)
          if (entry.value.hasValue && fixedValueFields.contains(entry.key)) fieldKey(entry.key): cut(entry.value.value),
      },
      'groupBy': cut(groupBy),
      'groupByColor': groupByColor,
      'trimLeadingZeros': trimLeadingZeros,
      'genderValues': genders,
      'categoryValues': categories,
    };
  }

  /// Firestore map keys can not be empty, and `__x__` names are reserved.
  static bool _storableKey(String key) => key.isNotEmpty && !(key.startsWith('__') && key.endsWith('__'));

  /// The saved document, or null when there is none or it is not a mapping
  /// this app can read. Unknown or invalid entries are left out.
  static ProductImportMapping ? fromMap(Map<String, dynamic> ? map) {
    if (map == null) return null;
    var version = map['version'];
    var headerRow = map['headerRow'];
    var headers = map['headers'];
    if (version is! num || version.toInt() != currentVersion) return null;
    if (headerRow is! num || headerRow < 1 || headers is! String) return null;
    String text(Object ? value) => value is String ? value : '';

    var fields = <ProductImportField, ImportFieldSource>{};
    var columns = map['columns'];
    var fixedValues = map['fixedValues'];
    for (var field in ProductImportField.values) {
      var column = columns is Map ? text(columns[fieldKey(field)]) : '';
      var value = fixedValues is Map && fixedValueFields.contains(field) ? text(fixedValues[fieldKey(field)]) : '';
      var source = ImportFieldSource(column: column, value: value);
      if (source.isSet) fields[field] = source;
    }
    var genders = <String, int>{};
    var savedGenders = map['genderValues'];
    if (savedGenders is Map) {
      savedGenders.forEach((key, value) {
        if (key is String && value is num && value == value.toInt() && ProductGender.isValid(value.toInt())) {
          genders[key] = value.toInt();
        }
      });
    }
    var categories = <String, String>{};
    var savedCategories = map['categoryValues'];
    if (savedCategories is Map) {
      savedCategories.forEach((key, value) {
        if (key is String && value is String && value.isNotEmpty) categories[key] = value;
      });
    }
    return ProductImportMapping(
      headerRow: headerRow.toInt(),
      headers: headers.isEmpty ? const [] : headers.split(headerSeparator),
      fields: fields,
      groupBy: text(map['groupBy']),
      groupByColor: map['groupByColor'] == true,
      trimLeadingZeros: map['trimLeadingZeros'] == true,
      genderValues: genders,
      categoryValues: categories,
    );
  }
}
