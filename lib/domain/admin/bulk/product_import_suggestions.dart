import 'package:babli_fashion/domain/category/entity/category.dart';

import 'product_import.dart';
import 'product_import_mapping.dart';
import 'product_import_values.dart';

/// Proposes a column matching for a file that is not the template, so the
/// admin only corrects what is wrong:
/// - columns by header name (exact names first, then names that contain a
///   key word), each column used once: "ITEM CODE" -> SKU, "MRP" -> Price,
///   "SHADE NAME" -> Colors, "PACK NAME" -> Sizes, "ITEM NAME W/O SHADE" ->
///   Title;
/// - Gender, when no header names it: a column whose values are mostly
///   genders ("BOYS", "GIRLS", "UNISEX"); Category, when no header names it:
///   the next "LEVEL" column after the gender's (ERP item levels);
/// - grouping: rows with the same value in a "without shade" / style column
///   become one product;
/// - values: genders by name (ProductImportValues.parseGender), categories
///   by name or id, else a new category named after the value.
class ProductImportSuggestions {

  /// A mapping for [table]. With [saved] (the business's last mapping), its
  /// choices win wherever this table has the columns it names.
  static ProductImportMapping suggest(
    SpreadsheetTable table,
    List<CategoryEntity> categories, {
    ProductImportMapping ? saved,
  }) {
    var fields = _columnsByName(table);
    var groupBy = _groupColumn(table, fields);
    var mapping = ProductImportMapping(
      headerRow: table.headerRowNumber,
      headers: table.headers,
      fields: fields,
      groupBy: groupBy,
    );
    if (saved != null) {
      // The same layout: exactly the admin's choices (a field left out on
      // purpose stays out). Another layout: the names suggest the rest.
      var merged = saved.matchesLayout(table) ? <ProductImportField, ImportFieldSource>{} : {...fields};
      saved.fields.forEach((field, source) {
        var column = source.hasColumn && ImportColumns.indexOf(table, source.column) != null ? source.column : '';
        if (column.isNotEmpty || source.hasValue) merged[field] = ImportFieldSource(column: column, value: source.value);
      });
      var savedGroup = saved.groupBy.isNotEmpty && ImportColumns.indexOf(table, saved.groupBy) != null
        ? saved.groupBy
        : (saved.groupBy.isEmpty ? '' : groupBy);
      mapping = mapping.copyWith(
        fields: merged,
        groupBy: savedGroup,
        groupByColor: saved.groupByColor,
        trimLeadingZeros: saved.trimLeadingZeros,
        genderValues: saved.genderValues,
        categoryValues: saved.categoryValues,
      );
    }
    return completeValues(mapping, table, categories);
  }

  /// Gives every gender and category value of the matched columns a match
  /// where one can be found, keeping the matches already chosen; matches to
  /// categories that no longer exist are dropped first. Genders that are not
  /// recognised ("UNIFORM") stay unmatched for the admin to choose.
  static ProductImportMapping completeValues(
    ProductImportMapping mapping,
    SpreadsheetTable table,
    List<CategoryEntity> categories,
  ) {
    var genders = {...mapping.genderValues};
    var genderColumn = ImportColumns.indexOf(table, mapping.source(ProductImportField.gender).column);
    if (genderColumn != null) {
      for (var value in ImportColumns.distinctValues(table, genderColumn)) {
        if (genders.containsKey(value.key)) continue;
        var code = ProductImportValues.parseGender(value.value);
        if (code != null) genders[value.key] = code;
      }
    }

    var chosen = <String, String>{
      for (var entry in mapping.categoryValues.entries)
        if (ProductImportCategories.resolve(entry.value, categories) != null) entry.key: entry.value,
    };
    var categoryColumn = ImportColumns.indexOf(table, mapping.source(ProductImportField.category).column);
    if (categoryColumn != null) {
      for (var value in ImportColumns.distinctValues(table, categoryColumn)) {
        if (chosen.containsKey(value.key)) continue;
        chosen[value.key] = matchCategory(value.value, categories)?.categoryId
          ?? ProductImportCategories.newId(ProductImportValues.titleCase(value.value));
      }
    }
    var fixed = mapping.source(ProductImportField.category);
    var fields = mapping.fields;
    if (fixed.hasValue && ProductImportCategories.resolve(fixed.value, categories) == null) {
      fields = {...fields, ProductImportField.category: fixed.copyWith(value: '')};
    }
    return mapping.copyWith(genderValues: genders, categoryValues: chosen, fields: fields);
  }

  /// The category named [value] (title or id, case and spaces ignored), or
  /// null when none or several match.
  static CategoryEntity ? matchCategory(String value, List<CategoryEntity> all) {
    // A value names a top-level category; subcategories have their own column.
    var categories = CategoryTree.topLevel(all);
    var key = ProductImportValues.looseKey(value);
    var byId = categories.where((category) => category.categoryId.trim().toLowerCase() == key).toList();
    if (byId.length == 1) return byId.single;
    var byTitle = categories.where((category) => ProductImportValues.looseKey(category.title) == key).toList();
    return byTitle.length == 1 ? byTitle.single : null;
  }

  // ------------------------------------------------------------- Columns

  /// Normalised header names that mean a field, best first.
  static const _exact = <ProductImportField, List<String>>{
    ProductImportField.sku: ['sku', 'skucode', 'skuid', 'itemcode', 'productcode', 'articlecode', 'stylecode',
      'code', 'articleno', 'itemno'],
    ProductImportField.title: ['title', 'itemnamewoshade', 'itemnamewithoutshade', 'productname', 'itemname',
      'producttitle', 'name', 'product', 'stylename', 'articlename'],
    ProductImportField.category: ['category', 'categoryname', 'categoryid', 'department',
      'producttype', 'itemtype', 'section'],
    ProductImportField.subcategory: ['subcategory', 'subcategoryname', 'subcategoryid', 'subcat', 'subgroup',
      'subdepartment'],
    ProductImportField.gender: ['gender', 'sex', 'genderage'],
    ProductImportField.price: ['price', 'mrp', 'listprice', 'regularprice', 'originalprice', 'retailprice', 'rate'],
    ProductImportField.discountedPrice: ['discountedprice', 'discountprice', 'saleprice', 'offerprice',
      'specialprice', 'sellingprice'],
    ProductImportField.stock: ['stock', 'quantity', 'qty', 'inventory', 'stockquantity', 'unitsinstock',
      'closingstock', 'closingqty', 'balanceqty', 'availableqty', 'soh'],
    ProductImportField.sizes: ['sizes', 'size', 'availablesizes', 'packname', 'packsize', 'pack'],
    ProductImportField.colors: ['colors', 'colours', 'color', 'colour', 'shadename', 'shade', 'shades'],
    ProductImportField.images: ['imageurls', 'images', 'image', 'imageurl', 'imagelinks', 'imagelink', 'photos',
      'photourls'],
    ProductImportField.description: ['description', 'itemdescription', 'productdescription', 'details', 'desc'],
    ProductImportField.hidden: ['hidden', 'hide', 'archived'],
  };

  /// Key words a header may contain, best first.
  static const _contains = <ProductImportField, List<String>>{
    ProductImportField.sku: ['sku', 'itemcode', 'code'],
    ProductImportField.title: ['woshade', 'withoutshade', 'withoutcolour', 'withoutcolor', 'name', 'title'],
    ProductImportField.subcategory: ['subcategory', 'subcat', 'subgroup'],
    ProductImportField.category: ['category', 'department'],
    ProductImportField.gender: ['gender'],
    ProductImportField.price: ['mrp', 'price'],
    ProductImportField.discountedPrice: ['discount', 'saleprice', 'offer'],
    ProductImportField.stock: ['stock', 'qty', 'quantity'],
    ProductImportField.sizes: ['size'],
    ProductImportField.colors: ['colour', 'color', 'shade'],
    ProductImportField.images: ['image', 'photo', 'picture'],
    ProductImportField.description: ['description'],
  };

  static int _score(ProductImportField field, String header) {
    var key = ProductImportColumns.normalizeHeader(header);
    if (key.isEmpty) return 0;
    var exact = _exact[field] ?? const [];
    var index = exact.indexOf(key);
    if (index >= 0) return 100 - index;
    var words = _contains[field] ?? const [];
    for (var i = 0; i < words.length; i++) {
      if (key.contains(words[i])) return 50 - i;
    }
    return 0;
  }

  static Map<ProductImportField, ImportFieldSource> _columnsByName(SpreadsheetTable table) {
    var candidates = <(int, ProductImportField, int)>[];
    for (var i = 0; i < table.headers.length; i++) {
      for (var field in ProductImportField.values) {
        var score = _score(field, table.headers[i]);
        if (score > 0) candidates.add((score, field, i));
      }
    }
    // Best score first; a tie goes to the column further left.
    candidates.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$3.compareTo(b.$3));
    var fields = <ProductImportField, int>{};
    var used = <int>{};
    for (var (_, field, index) in candidates) {
      if (fields.containsKey(field) || used.contains(index)) continue;
      fields[field] = index;
      used.add(index);
    }

    if (!fields.containsKey(ProductImportField.gender)) {
      var column = _genderColumn(table, used);
      if (column != null) {
        fields[ProductImportField.gender] = column;
        used.add(column);
      }
    }
    if (!fields.containsKey(ProductImportField.category)) {
      var column = _levelColumn(table, used, after: fields[ProductImportField.gender]);
      if (column != null) {
        fields[ProductImportField.category] = column;
        used.add(column);
      }
    }
    // ERP item levels: the level after the category's is its subcategory.
    var categoryColumn = fields[ProductImportField.category];
    if (!fields.containsKey(ProductImportField.subcategory) && categoryColumn != null &&
        _level.hasMatch(ProductImportColumns.normalizeHeader(table.headers[categoryColumn]))) {
      var column = _levelColumn(table, used, after: categoryColumn);
      if (column != null && column > categoryColumn) {
        fields[ProductImportField.subcategory] = column;
        used.add(column);
      }
    }
    return {
      for (var entry in fields.entries)
        entry.key: ImportFieldSource(column: ImportColumns.keyOf(table, entry.value)),
    };
  }

  /// A column (not in [used]) whose rows mostly hold genders by name, with
  /// few distinct values.
  static int ? _genderColumn(SpreadsheetTable table, Set<int> used) {
    for (var i = 0; i < table.headers.length; i++) {
      if (used.contains(i)) continue;
      var values = ImportColumns.distinctValues(table, i);
      if (values.isEmpty || values.length > 20) continue;
      var total = 0;
      var genders = 0;
      var named = false;
      for (var value in values) {
        total += value.count;
        if (ProductImportValues.parseGender(value.value) != null) {
          genders += value.count;
          if (RegExp('[a-z]', caseSensitive: false).hasMatch(value.value)) named = true;
        }
      }
      if (named && genders * 10 >= total * 6) return i;
    }
    return null;
  }

  static final _level = RegExp(r'^(level|lvl|l)(\d+)$');

  /// The first "LEVEL n" column (not in [used]) right of [after], or the
  /// first one when [after] is not a level column.
  static int ? _levelColumn(SpreadsheetTable table, Set<int> used, {int ? after}) {
    var levels = [
      for (var i = 0; i < table.headers.length; i++)
        if (!used.contains(i) && _level.hasMatch(ProductImportColumns.normalizeHeader(table.headers[i]))) i,
    ];
    if (levels.isEmpty) return null;
    var start = after != null && _level.hasMatch(ProductImportColumns.normalizeHeader(table.headers[after])) ? after : -1;
    return levels.where((i) => i > start).firstOrNull ?? levels.first;
  }

  static const _groupWords = ['woshade', 'withoutshade', 'withoutcolour', 'withoutcolor', 'stylename', 'stylecode',
    'styleno', 'style', 'articlename'];

  /// A "without shade" or style column whose values repeat (so grouping
  /// combines rows), or ''.
  static String _groupColumn(SpreadsheetTable table, Map<ProductImportField, ImportFieldSource> fields) {
    for (var word in _groupWords) {
      for (var i = 0; i < table.headers.length; i++) {
        if (!ProductImportColumns.normalizeHeader(table.headers[i]).contains(word)) continue;
        var distinct = ImportColumns.distinctValues(table, i).length;
        if (distinct > 0 && distinct < table.rows.length) return ImportColumns.keyOf(table, i);
      }
    }
    return '';
  }
}
