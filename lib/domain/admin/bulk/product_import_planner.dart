import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

import '../entities/product_draft.dart';
import '../product_draft_validator.dart';
import 'product_import.dart';
import 'product_import_values.dart';

/// Turns a [SpreadsheetTable] into a [ProductImportPlan] without touching
/// Firebase, so the admin can review every row before anything is saved.
///
/// File errors (nothing is importable, and no rows are planned): no known
/// column at all; a required column is missing; two columns name the same
/// field; no data rows; more than [ProductImportColumns.maxRows] rows.
/// Unknown columns are ignored and listed in the notices, and so are columns
/// with values but no name (by column letter) and rows that only have text
/// in ignored columns.
///
/// Rows:
/// - SKU is required in every row, normalised with
///   ProductDraftValidator.normalizeSku and checked like the editor does. An
///   SKU used by more than one row of the file makes all of those rows
///   invalid. Existing products are matched by their normalised SKU; an SKU
///   used by several existing products makes the row invalid.
/// - Existing SKU: invalid unless [updateExisting]; otherwise the existing
///   product with the row's filled-in cells applied (an empty cell keeps the
///   current value), action update with the columns whose value really
///   changes (compared after trimming), or unchanged when nothing differs.
/// - New SKU: every required column must be filled; a new draft with id
///   `newProductId()`, salesNumber 0, stock null when empty, not hidden when
///   empty, discounted price 0 when empty.
/// - Category: id or title (case-insensitive, spaces collapsed) of a
///   category in the context; a title shared by several categories asks for
///   the id. Gender (any case, punctuation ignored, so "Men's" works):
///   Men/Mens/Man/Male/Gents/M/1, Women/Womens/Woman/Female/F/W/Ladies/Lady/2,
///   Unisex/Both/3, Boys/Boy/4, Girls/Girl/5 or Kids/Children/Baby/Infant/6
///   (ProductImportValues.parseGender, codes of ProductGender).
///   Prices: number with optional ₹, Rs, INR, "/-" and thousands separators
///   (Indian grouping too; the last group has 3 digits, so a decimal comma
///   such as "149,50" is refused) and at most 2 decimals (so "1.499" written
///   for 1,499 is refused, not saved as 1.50); a percentage ("50%", also a
///   percent-formatted Excel cell) is refused. Stock: whole number >= 0,
///   with at most 2 decimals for the same reason ("1.000" is refused, not
///   saved as 1; "25.0" is 25).
///   Title: spaces and line breaks collapsed. Sizes and colors: separated
///   by commas, semicolons or new lines, duplicates (case-insensitive)
///   dropped. Colors: a known name
///   (ProductImportColors: the editor presets plus common names, stored with
///   the listed spelling) or "Name #RRGGBB" / "Name (#RRGGBB)" (the typed
///   name) / "#RRGGBB" (named after the code); #RGB works too. Images:
///   https:// links separated by commas, semicolons, spaces or new lines (a
///   comma inside a link is kept), at most 2048 characters each, saved with
///   a lower-case "https://"; http:// links are refused because Android
///   blocks cleartext images. Hidden:
///   Yes/No/Y/N/True/False/1/0. A cell starting with "=" is a formula: the
///   row asks for the value.
/// - The resulting draft must pass ProductDraftValidator; its errors are
///   reported on the matching column (a column that already has an error
///   is not reported twice).
/// - Warnings: a new row whose title matches an existing product without an
///   SKU (probably a duplicate); share-page links of Google Drive, Google
///   Photos or Dropbox (not direct images).
class ProductImportPlanner {

  static ProductImportPlan plan({
    required SpreadsheetTable table,
    required String fileName,
    required ProductImportContext context,
    required bool updateExisting,
    required String Function() newProductId,
  }) {
    var fileErrors = <String>[];
    var notices = <String>[];

    // Columns: header index of every known field.
    var columns = <ProductImportField, int>{};
    var sameField = <ProductImportField, List<String>>{};
    var ignored = <String>[];
    // Indexes of columns with values but no name.
    var unnamed = <int>[];
    for (var i = 0; i < table.headers.length; i++) {
      var header = table.headers[i].trim();
      var field = ProductImportColumns.match(header);
      if (field == null) {
        if (header.isNotEmpty) {
          ignored.add(header);
        } else if (table.rows.any((row) => i < row.cells.length && row.cells[i].trim().isNotEmpty)) {
          unnamed.add(i);
        }
      } else if (columns.containsKey(field)) {
        sameField.putIfAbsent(field, () => [table.headers[columns[field]!].trim()]).add(header);
      } else {
        columns[field] = i;
      }
    }

    var headerRow = table.headerRowNumber;
    if (columns.isEmpty) {
      fileErrors.add('No product columns were found in row $headerRow. Put the column names (SKU, Title, '
        'Category, ...) in the first row, or download the template and copy your products into it.');
    } else {
      var missing = [
        for (var column in ProductImportColumns.requiredColumns)
          if (!columns.containsKey(column.field)) column.header,
      ];
      if (missing.length == 1) {
        fileErrors.add('The "${missing.single}" column is missing. Add it to the header row (row $headerRow). '
          'It can stay empty in rows that update existing products.');
      } else if (missing.isNotEmpty) {
        fileErrors.add('These columns are missing: ${missing.join(', ')}. Add them to the header row '
          '(row $headerRow). They can stay empty in rows that update existing products.');
      }
      sameField.forEach((field, headers) {
        var names = headers.map((header) => '"$header"').toList();
        fileErrors.add('The columns ${_joinAnd(names)} ${names.length == 2 ? 'both' : 'all'} mean '
          '${ProductImportColumns.of(field).header}. Keep only one of them.');
      });
    }
    if (ignored.isNotEmpty) {
      var names = ignored.map((header) => '"$header"').toList();
      notices.add(names.length == 1
        ? 'The column ${names.single} is not used and was ignored.'
        : 'These columns are not used and were ignored: ${_listSome(names)}.');
    }
    if (unnamed.isNotEmpty) {
      var letters = unnamed.map(ProductImportColumns.letters).toList();
      notices.add(letters.length == 1
        ? 'Column ${letters.single} has values but no name in row $headerRow, so it was ignored. If you need '
          'it, type its name in row $headerRow (e.g. Hidden) and upload the file again.'
        : 'Columns ${_listSome(letters)} have values but no name in row $headerRow, so they were ignored. If you '
          'need them, type their names in row $headerRow (e.g. Hidden) and upload the file again.');
    }

    // Rows with text only in ignored columns do not describe a product.
    var rows = <SpreadsheetRow>[];
    var skipped = <int>[];
    for (var row in table.rows) {
      var hasData = columns.values.any((index) => index < row.cells.length && row.cells[index].trim().isNotEmpty);
      if (hasData) {
        rows.add(row);
      } else {
        skipped.add(row.rowNumber);
      }
    }
    if (columns.isNotEmpty && skipped.isNotEmpty) {
      var numbers = skipped.map((number) => '$number').toList();
      notices.add(skipped.length == 1
        ? 'Row ${skipped.single} was skipped: it only has text in ignored columns.'
        : 'Rows ${_listSome(numbers)} were skipped: they only have text in ignored columns.');
    }

    if (columns.isNotEmpty && rows.isEmpty) {
      fileErrors.add('The file has no products. Add one product per row below the header row and upload it again.');
    } else if (rows.length > ProductImportColumns.maxRows) {
      // The reader refuses such files first; this guards tables built otherwise.
      fileErrors.add('The file has ${rows.length} products. Upload at most ${ProductImportColumns.maxRowsLabel} '
        'products per file: split it into smaller files.');
    }

    var planned = <ProductImportRow>[];
    if (fileErrors.isEmpty) {
      var planner = _RowPlanner(
        columns: columns,
        rows: rows,
        context: context,
        updateExisting: updateExisting,
        newProductId: newProductId,
      );
      planned = [for (var row in rows) planner.plan(row)];
    }

    return ProductImportPlan(
      fileName: fileName,
      sheetName: table.sheetName,
      updateExisting: updateExisting,
      fileErrors: fileErrors,
      notices: notices,
      rows: planned,
    );
  }
}

/// Plans single rows with the indexes built once per file.
class _RowPlanner {
  final Map<ProductImportField, int> columns;
  final ProductImportContext context;
  final bool updateExisting;
  final String Function() newProductId;

  /// Normalised SKU -> row numbers using it in the file.
  final _rowsBySku = <String, List<int>>{};

  /// Normalised SKU -> existing products.
  final _productsBySku = <String, List<ProductEntity>>{};

  /// Loose title -> existing products without an SKU.
  final _productsWithoutSku = <String, List<ProductEntity>>{};

  final _categoriesById = <String, List<CategoryEntity>>{};
  final _categoriesByTitle = <String, List<CategoryEntity>>{};

  _RowPlanner({
    required this.columns,
    required List<SpreadsheetRow> rows,
    required this.context,
    required this.updateExisting,
    required this.newProductId,
  }) {
    for (var row in rows) {
      var sku = _cell(row, ProductImportField.sku);
      if (sku.startsWith('=')) continue;
      var key = ProductDraftValidator.normalizeSku(sku);
      if (key.isNotEmpty) _rowsBySku.putIfAbsent(key, () => []).add(row.rowNumber);
    }
    for (var product in context.products) {
      var key = ProductDraftValidator.normalizeSku(product.sku);
      if (key.isNotEmpty) {
        _productsBySku.putIfAbsent(key, () => []).add(product);
      } else {
        _productsWithoutSku.putIfAbsent(ProductImportValues.looseKey(product.title), () => []).add(product);
      }
    }
    // A Category cell names a top-level category; a Subcategory cell one of
    // its subcategories.
    var topLevel = _topLevel;
    for (var category in topLevel) {
      _categoriesById.putIfAbsent(category.categoryId.trim().toLowerCase(), () => []).add(category);
      _categoriesByTitle.putIfAbsent(ProductImportValues.looseKey(category.title), () => []).add(category);
    }
    var topIds = {for (var category in topLevel) category.categoryId};
    for (var category in context.categories) {
      if (category.isSubcategory && !topIds.contains(category.categoryId)) {
        _subcategoriesByParent.putIfAbsent(category.parentId.trim(), () => []).add(category);
      }
    }
  }

  /// Parent category id -> its subcategories.
  final _subcategoriesByParent = <String, List<CategoryEntity>>{};

  /// The categories a Category cell can name.
  late final List<CategoryEntity> _topLevel = CategoryTree.topLevel(context.categories);

  String _cell(SpreadsheetRow row, ProductImportField field) {
    var index = columns[field];
    if (index == null || index >= row.cells.length) return '';
    return row.cells[index].trim();
  }

  ProductImportRow plan(SpreadsheetRow row) {
    var errors = <ProductImportIssue>[];
    var warnings = <ProductImportIssue>[];
    void error(ProductImportField ? field, String message) => errors.add(ProductImportIssue(field, message));
    bool hasError(ProductImportField field) => errors.any((issue) => issue.field == field);

    var cells = {for (var field in columns.keys) field: _cell(row, field)};
    String text(ProductImportField field) => cells[field] ?? '';
    bool filled(ProductImportField field) => text(field).isNotEmpty;

    // A formula cannot be imported: its result is not in every file.
    for (var field in ProductImportField.values) {
      var value = text(field);
      if (value.startsWith('=')) {
        error(field, '${_header(field)} has a formula (${_quote(value)}). Type the value instead, or copy the '
          'column and paste it back with Paste special > Values only.');
      }
    }
    bool usable(ProductImportField field) => filled(field) && !text(field).startsWith('=');

    // SKU: decides between a new product and an update.
    var rawSku = text(ProductImportField.sku);
    var sku = ProductDraftValidator.normalizeSku(rawSku);
    var skuUsable = false;
    ProductEntity ? existing;
    // The single product with this SKU, also when the row cannot update it.
    ProductEntity ? matched;
    if (!rawSku.startsWith('=')) {
      if (sku.isEmpty) {
        error(ProductImportField.sku, 'Enter an SKU. Every product needs its own code, e.g. BF-TSHIRT-001.');
      } else {
        var problem = ProductDraftValidator.validate(ProductDraft.empty('').copyWith(sku: sku))[ProductDraftValidator.fieldSku];
        var fileRows = _rowsBySku[sku] ?? const <int>[];
        var matches = _productsBySku[sku] ?? const <ProductEntity>[];
        if (matches.length == 1) matched = matches.single;
        if (problem != null) {
          error(ProductImportField.sku, 'SKU ${_quote(rawSku)} is not valid. $problem');
        } else if (fileRows.length > 1) {
          error(ProductImportField.sku, 'SKU "$sku" is in rows ${_joinAnd(fileRows.map((number) => '$number').toList())}. '
            'Use each SKU in one row only.');
        } else if (matches.length > 1) {
          var titles = matches.map((product) => '"${product.title}"').toList();
          error(ProductImportField.sku, 'SKU "$sku" is used by ${matches.length} products: ${_listSome(titles)}. '
            'Give each of them its own SKU in the product editor, then upload the file again.');
        } else if (matches.length == 1 && !updateExisting) {
          error(ProductImportField.sku, 'SKU "$sku" already belongs to "${matches.single.title}". Turn on '
            '"Update existing products" to update it, or use a new SKU.');
        } else {
          skuUsable = true;
          existing = matches.isEmpty ? null : matches.single;
        }
      }
    }

    // Every filled cell is read, so all problems of the row show at once.
    String ? title = usable(ProductImportField.title)
      ? ProductImportValues.collapseSpaces(text(ProductImportField.title))
      : null;
    String ? categoryId = usable(ProductImportField.category)
      ? _category(text(ProductImportField.category), error)
      : null;
    String ? subcategoryId;
    if (usable(ProductImportField.subcategory)) {
      var parentId = categoryId ?? matched?.categoryId;
      if (parentId == null || parentId.trim().isEmpty) {
        if (!hasError(ProductImportField.category)) {
          error(ProductImportField.subcategory, 'Fill in Category to choose a subcategory.');
        }
      } else {
        subcategoryId = _subcategory(text(ProductImportField.subcategory), parentId, error);
      }
    }

    int ? gender;
    if (usable(ProductImportField.gender)) {
      gender = ProductImportValues.parseGender(text(ProductImportField.gender));
      if (gender == null) {
        error(ProductImportField.gender, 'Gender ${_quote(text(ProductImportField.gender))} is not valid. '
          'Enter ${ProductGender.choices}.');
      }
    }

    num ? price;
    if (usable(ProductImportField.price)) {
      var value = text(ProductImportField.price);
      price = ProductImportValues.parseNumber(value, currency: true);
      if (price == null && value.endsWith('%')) {
        error(ProductImportField.price, 'Price ${_quote(value)} is a percentage. Enter the price in rupees, e.g. 799.');
      } else if (price == null) {
        error(ProductImportField.price, 'Price ${_quote(value)} is not a number. '
          'Enter the amount in rupees, e.g. 799 or 1299.50.');
      } else if (ProductImportValues.decimalPlaces(value, currency: true) > 2) {
        // Paise have 2 digits: "1.499" is more likely 1,499 written with a dot.
        price = null;
        error(ProductImportField.price, 'Price ${_quote(value)} has more than 2 decimals. Enter rupees and paise, '
          'e.g. 1499 or 1499.50 (the dot is the decimal point).');
      }
    }

    num ? discountedPrice;
    if (usable(ProductImportField.discountedPrice)) {
      var value = text(ProductImportField.discountedPrice);
      discountedPrice = ProductImportValues.parseNumber(value, currency: true);
      if (discountedPrice == null && value.endsWith('%')) {
        error(ProductImportField.discountedPrice, 'Discounted price ${_quote(value)} is a percentage. '
          'Enter the sale price in rupees, e.g. 599.');
      } else if (discountedPrice == null) {
        error(ProductImportField.discountedPrice, 'Discounted price ${_quote(value)} '
          'is not a number. Enter the sale price in rupees, e.g. 599, or 0 for no discount.');
      } else if (ProductImportValues.decimalPlaces(value, currency: true) > 2) {
        discountedPrice = null;
        error(ProductImportField.discountedPrice, 'Discounted price ${_quote(value)} has more than 2 decimals. '
          'Enter rupees and paise, e.g. 599 or 599.50 (the dot is the decimal point).');
      }
    }

    int ? stock;
    if (usable(ProductImportField.stock)) {
      var value = text(ProductImportField.stock);
      var number = ProductImportValues.parseNumber(value);
      if (number == null) {
        error(ProductImportField.stock, 'Stock ${_quote(value)} is not a number. Enter the units in stock, e.g. 25.');
      } else if (ProductImportValues.decimalPlaces(value) > 2) {
        // "1.000" is more likely 1,000 written with a dot than 1.
        error(ProductImportField.stock, 'Stock ${_quote(value)} is unclear. Enter whole units without separators '
          'or decimals, e.g. 1000 or 1.');
      } else if (number != number.truncate()) {
        error(ProductImportField.stock, 'Stock ${_quote(value)} is not a whole number. Enter whole units, e.g. 25.');
      } else if (number < 0) {
        error(ProductImportField.stock, 'Stock ${_quote(value)} cannot be negative. Enter 0 or more.');
      } else {
        stock = number.toInt();
      }
    }

    List<String> ? sizes;
    if (usable(ProductImportField.sizes)) {
      sizes = ProductImportValues.splitList(text(ProductImportField.sizes));
      if (sizes.isEmpty) {
        error(ProductImportField.sizes, 'Sizes ${_quote(text(ProductImportField.sizes))} has no sizes. '
          'Enter sizes separated by commas, e.g. S, M, L.');
      }
    }

    List<ProductColorEntity> ? colors;
    if (usable(ProductImportField.colors)) {
      colors = _colors(text(ProductImportField.colors), error);
    }

    List<String> ? images;
    if (usable(ProductImportField.images)) {
      images = _images(text(ProductImportField.images), error, warnings);
    }

    String ? description = usable(ProductImportField.description) ? text(ProductImportField.description) : null;

    bool ? hidden;
    if (usable(ProductImportField.hidden)) {
      hidden = ProductImportValues.parseYesNo(text(ProductImportField.hidden));
      if (hidden == null) {
        error(ProductImportField.hidden, 'Hidden ${_quote(text(ProductImportField.hidden))} is not valid. '
          'Enter Yes to hide the product or No to show it.');
      }
    }

    var rowTitle = title ?? matched?.title ?? '';
    ProductDraft ? draft;
    if (skuUsable) {
      var current = existing;
      if (current == null) {
        for (var column in ProductImportColumns.requiredColumns) {
          if (!filled(column.field)) {
            error(column.field, 'Fill in ${column.header}: it is required for a new product.');
          }
        }
        draft = ProductDraft.empty(newProductId()).copyWith(
          title: title ?? '',
          categoryId: categoryId ?? '',
          subcategoryId: subcategoryId ?? '',
          gender: gender,
          price: price ?? 0,
          discountedPrice: discountedPrice ?? 0,
          sizes: sizes ?? const [],
          colors: colors ?? const [],
          images: images ?? const [],
          salesNumber: 0,
          stock: () => stock,
          archived: hidden ?? false,
          description: description ?? '',
          sku: sku,
        );
        if (title != null) {
          var twins = _productsWithoutSku[ProductImportValues.looseKey(title)] ?? const <ProductEntity>[];
          if (twins.isNotEmpty) {
            warnings.add(ProductImportIssue(ProductImportField.title, 'A product named "${twins.first.title}" '
              'already exists without an SKU. If this row is the same product, add the SKU to it in the '
              'product editor instead, so it is not created twice.'));
          }
        }
      } else {
        draft = ProductDraft.fromEntity(current).copyWith(
          title: title,
          categoryId: categoryId,
          // A new category without a subcategory cell leaves the old
          // category's subcategory behind.
          subcategoryId: subcategoryId ??
            (categoryId != null && categoryId.trim() != current.categoryId.trim() ? '' : null),
          gender: gender,
          price: price,
          discountedPrice: discountedPrice,
          sizes: sizes,
          colors: colors,
          images: images,
          stock: stock != null ? () => stock : null,
          archived: hidden,
          description: description,
          sku: sku,
        );
      }

      ProductDraftValidator.validate(draft).forEach((key, message) {
        var field = _validatorFields[key];
        if (field != null && hasError(field)) return;
        error(field, _validatorMessage(key, message, draft!, filled: field != null && filled(field), isUpdate: current != null));
      });
    }

    if (errors.isNotEmpty || draft == null) {
      return ProductImportRow(
        rowNumber: row.rowNumber,
        sku: sku,
        title: rowTitle,
        action: ProductImportAction.invalid,
        errors: errors,
        warnings: warnings,
      );
    }

    var product = existing;
    if (product == null) {
      return ProductImportRow(
        rowNumber: row.rowNumber,
        sku: sku,
        title: rowTitle,
        action: ProductImportAction.create,
        draft: draft,
        warnings: warnings,
      );
    }
    var changes = _changes(product, draft);
    return ProductImportRow(
      rowNumber: row.rowNumber,
      sku: sku,
      title: rowTitle,
      action: changes.isEmpty ? ProductImportAction.unchanged : ProductImportAction.update,
      draft: draft,
      existing: product,
      changes: changes,
      warnings: warnings,
    );
  }

  // ---------------------------------------------------------------- Values

  /// The subcategory of [parentId] named [value] (id or title, case and
  /// spaces ignored).
  String ? _subcategory(String value, String parentId, void Function(ProductImportField ?, String) error) {
    var key = ProductImportValues.looseKey(value);
    var children = _subcategoriesByParent[parentId.trim()] ?? const <CategoryEntity>[];
    var byId = children.where((category) => ProductImportValues.looseKey(category.categoryId) == key).toList();
    if (byId.length == 1) return byId.single.categoryId;
    var byTitle = children.where((category) => ProductImportValues.looseKey(category.title) == key).toList();
    if (byTitle.length == 1) return byTitle.single.categoryId;
    var parent = _categoriesById[parentId.trim().toLowerCase()];
    var parentName = parent == null || parent.isEmpty ? 'this category' : '"${parent.first.title.trim()}"';
    if (byTitle.length > 1) {
      error(ProductImportField.subcategory, 'Subcategory ${_quote(value)} matches ${byTitle.length} subcategories of '
        '$parentName. Enter the subcategory id instead: '
        '${_listSome(byTitle.map((category) => category.categoryId).toList())}.');
    } else if (children.isEmpty) {
      error(ProductImportField.subcategory, 'Subcategory ${_quote(value)} not found: $parentName has no '
        'subcategories. Add it in the Categories section first, or leave the cell empty.');
    } else {
      var names = children.map((category) => category.title.trim()).toList();
      error(ProductImportField.subcategory, 'Subcategory ${_quote(value)} not found in $parentName. '
        'Use one of: ${_listSome(names)}.');
    }
    return null;
  }

  String ? _category(String value, void Function(ProductImportField ?, String) error) {
    var key = ProductImportValues.looseKey(value);
    var byId = _categoriesById[key] ?? const <CategoryEntity>[];
    if (byId.length == 1) return byId.single.categoryId;
    var byTitle = _categoriesByTitle[key] ?? const <CategoryEntity>[];
    if (byTitle.length == 1) return byTitle.single.categoryId;
    if (byTitle.length > 1) {
      error(ProductImportField.category, 'Category ${_quote(value)} matches ${byTitle.length} categories. '
        'Enter the category id instead: ${_listSome(byTitle.map((category) => category.categoryId).toList())}.');
    } else if (_topLevel.isEmpty) {
      error(ProductImportField.category, 'Category ${_quote(value)} not found. Add the category in the '
        'Categories section first.');
    } else {
      var names = _topLevel.map((category) => category.title.trim()).toList();
      error(ProductImportField.category, 'Category ${_quote(value)} not found. Use one of: ${_listSome(names)}.');
    }
    return null;
  }

  List<ProductColorEntity> ? _colors(String value, void Function(ProductImportField ?, String) error) {
    var colors = <ProductColorEntity>[];
    var seen = <String>{};
    var problems = 0;
    for (var entry in ProductImportValues.splitList(value)) {
      var color = ProductImportValues.parseColor(entry);
      if (color == null) {
        problems++;
        if (ProductImportValues.hasHexCode(entry)) {
          error(ProductImportField.colors, 'Color ${_quote(entry)} has an invalid hex code. Use # and 6 digits '
            'or letters A-F, e.g. "Mint #98FF98".');
        } else {
          error(ProductImportField.colors, 'Color ${_quote(entry)} is not a known color name. Add a hex code, '
            'e.g. "$entry #3B82F6", or use a name from the color list in the template.');
        }
      } else if (color.title.length > ProductDraftValidator.maxColorNameLength) {
        problems++;
        error(ProductImportField.colors, 'Color name ${_quote(color.title)} is too long. Keep color names under '
          '${ProductDraftValidator.maxColorNameLength} characters.');
      } else if (seen.add(color.title.toLowerCase())) {
        colors.add(color);
      }
    }
    if (colors.isEmpty && problems == 0) {
      error(ProductImportField.colors, 'Colors ${_quote(value)} has no colors. Enter colors separated by commas, '
        'e.g. Black, White.');
    }
    return problems == 0 ? colors : null;
  }

  List<String> ? _images(
    String value,
    void Function(ProductImportField ?, String) error,
    List<ProductImportIssue> warnings,
  ) {
    var links = ProductImportValues.splitImageLinks(value);
    var problems = 0;
    for (var link in links) {
      var lower = link.toLowerCase();
      var uri = Uri.tryParse(link);
      if (lower.startsWith('http://')) {
        problems++;
        error(ProductImportField.images, 'Image link ${_quote(link)} starts with http://. Use its https:// '
          'address: phones only show images from secure links.');
      } else if (!lower.startsWith('https://')) {
        problems++;
        error(ProductImportField.images, 'Image link ${_quote(link)} must start with https://.');
      } else if (uri == null || uri.host.isEmpty) {
        problems++;
        error(ProductImportField.images, 'Image link ${_quote(link)} is not a complete web address. '
          'Copy the full link of the image.');
      } else if (link.length > _maxLinkLength) {
        problems++;
        error(ProductImportField.images, 'Image link ${_quote(link)} is too long (over $_maxLinkLength '
          'characters). Use a shorter link.');
      } else if (ProductImportValues.isSharePage(link)) {
        warnings.add(ProductImportIssue(ProductImportField.images, 'Image link ${_quote(link)} opens a sharing '
          'page, not the image itself, so the photo may not show. Use a direct image link (it usually ends in '
          '.jpg, .png or .webp), or add the photo in the product editor.'));
      }
    }
    if (links.isEmpty) {
      problems++;
      error(ProductImportField.images, 'Image URLs ${_quote(value)} has no links. Enter image links starting '
        'with https://, separated by commas.');
    }
    // Saved with a lower-case "https://": the store does not load a link that
    // starts with "Https://" (as a phone keyboard may type it).
    return problems == 0 ? {for (var link in links) 'https://${link.substring(8)}'}.toList() : null;
  }

  // ------------------------------------------------------------ Validation

  static const _maxLinkLength = 2048;

  static const _validatorFields = <String, ProductImportField>{
    ProductDraftValidator.fieldTitle: ProductImportField.title,
    ProductDraftValidator.fieldCategory: ProductImportField.category,
    ProductDraftValidator.fieldGender: ProductImportField.gender,
    ProductDraftValidator.fieldPrice: ProductImportField.price,
    ProductDraftValidator.fieldDiscountedPrice: ProductImportField.discountedPrice,
    ProductDraftValidator.fieldSizes: ProductImportField.sizes,
    ProductDraftValidator.fieldColors: ProductImportField.colors,
    ProductDraftValidator.fieldImages: ProductImportField.images,
    ProductDraftValidator.fieldStock: ProductImportField.stock,
    ProductDraftValidator.fieldDescription: ProductImportField.description,
    ProductDraftValidator.fieldSku: ProductImportField.sku,
  };

  /// The validator's message with the row's values for context. [filled]
  /// tells whether the column's cell has a value; in an update row an empty
  /// cell means the product's current value is the problem.
  static String _validatorMessage(
    String key,
    String message,
    ProductDraft draft, {
    required bool filled,
    required bool isUpdate,
  }) {
    if (key == ProductDraftValidator.fieldDiscountedPrice) {
      if (draft.discountedPrice < 0) return 'Discounted price cannot be negative. Enter 0 for no discount.';
      return filled || !isUpdate
        ? 'Discounted price ${_amount(draft.discountedPrice)} must be lower than the price '
          '${_amount(draft.price)}. Use 0 for no discount.'
        : 'The current discounted price ${_amount(draft.discountedPrice)} is not lower than the new price '
          '${_amount(draft.price)}. Enter a lower discounted price, or 0 for no discount.';
    }
    var field = _validatorFields[key];
    if (isUpdate && !filled && field != null) {
      return "$message Fill in ${_header(field)}: the product's current value is not valid.";
    }
    return switch (key) {
      ProductDraftValidator.fieldPrice => 'Price ${_amount(draft.price)} is not valid. $message',
      ProductDraftValidator.fieldTitle when draft.title.trim().length > ProductDraftValidator.maxTitleLength =>
        '$message This one has ${draft.title.trim().length}.',
      ProductDraftValidator.fieldDescription => '$message This one has ${draft.description.length}.',
      ProductDraftValidator.fieldSizes when draft.sizes.length > ProductDraftValidator.maxSizes =>
        '$message This row has ${draft.sizes.length}.',
      ProductDraftValidator.fieldColors when draft.colors.length > ProductDraftValidator.maxColors =>
        '$message This row has ${draft.colors.length}.',
      ProductDraftValidator.fieldImages when draft.images.length > ProductDraftValidator.maxImages =>
        '$message This row has ${draft.images.length}.',
      _ => message,
    };
  }

  // --------------------------------------------------------------- Changes

  /// Columns whose value differs between [product] and [draft], compared as
  /// they are saved (trimmed text, non-empty list entries; titles also
  /// ignore repeated spaces).
  static List<ProductImportField> _changes(ProductEntity product, ProductDraft draft) {
    String title(String value) => ProductImportValues.collapseSpaces(value);
    return [
      if (title(draft.title) != title(product.title)) ProductImportField.title,
      if (draft.categoryId.trim() != product.categoryId.trim()) ProductImportField.category,
      if (draft.subcategoryId.trim() != product.subcategoryId.trim()) ProductImportField.subcategory,
      if (draft.gender != product.gender) ProductImportField.gender,
      if (draft.price != product.price) ProductImportField.price,
      if (draft.discountedPrice != product.discountedPrice) ProductImportField.discountedPrice,
      if (draft.stock != product.stock) ProductImportField.stock,
      if (!_sameTexts(draft.sizes, product.sizes)) ProductImportField.sizes,
      if (!_sameColors(draft.colors, product.colors)) ProductImportField.colors,
      if (!_sameTexts(draft.images, product.images)) ProductImportField.images,
      if (draft.description.trim() != product.description.trim()) ProductImportField.description,
      if (draft.archived != product.archived) ProductImportField.hidden,
    ];
  }

  static bool _sameTexts(List<String> a, List<String> b) {
    List<String> clean(List<String> values) =>
      values.map((value) => value.trim()).where((value) => value.isNotEmpty).toList();
    var left = clean(a);
    var right = clean(b);
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  static bool _sameColors(List<ProductColorEntity> a, List<ProductColorEntity> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].title.trim() != b[i].title.trim()) return false;
      if (a[i].rgb.length != b[i].rgb.length) return false;
      for (var c = 0; c < a[i].rgb.length; c++) {
        if (a[i].rgb[c] != b[i].rgb[c]) return false;
      }
    }
    return true;
  }
}

// ---------------------------------------------------------------- Messages

String _header(ProductImportField field) => ProductImportColumns.of(field).header;

/// [value] in quotes, on one line and shortened when long.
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

/// "a", "a and b", "a, b and c".
String _joinAnd(List<String> values) {
  if (values.length < 2) return values.join();
  return '${values.sublist(0, values.length - 1).join(', ')} and ${values.last}';
}

/// At most 8 values, then an ellipsis.
String _listSome(List<String> values) {
  const max = 8;
  if (values.length <= max) return values.join(', ');
  return '${values.take(max).join(', ')}, …';
}
