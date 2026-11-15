import 'dart:typed_data';

import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

import '../entities/product_draft.dart';

// Bulk product upload from an Excel (.xlsx) or CSV file:
//   SpreadsheetFile --read--> SpreadsheetTable --plan--> ProductImportPlan
//   (preview) --import--> ProductImportResult
// The SKU column is the key: a row whose SKU already belongs to a product
// updates that product, any other row creates a new product.

/// A file chosen by the admin.
class SpreadsheetFile {
  final String fileName;
  final Uint8List bytes;

  const SpreadsheetFile({
    required this.fileName,
    required this.bytes,
  });

  /// Lower-case extension without the dot, '' when there is none.
  String get extension {
    var dot = fileName.lastIndexOf('.');
    return dot < 0 || dot == fileName.length - 1 ? '' : fileName.substring(dot + 1).toLowerCase();
  }
}

/// One sheet of a spreadsheet read into text.
class SpreadsheetTable {
  final String sheetName;

  /// Row number of the header row as Excel shows it (1-based).
  final int headerRowNumber;

  /// Header cells as typed in the file, trimmed; '' for a column that has
  /// values but no name.
  final List<String> headers;

  /// Rows below the header; completely empty rows are left out.
  final List<SpreadsheetRow> rows;

  /// Non-empty rows above the header (at most
  /// [SpreadsheetTable.headerChoiceRows]), e.g. an export's title, so the
  /// admin can pick another header row ([withHeaderRow]).
  final List<SpreadsheetRow> leadingRows;

  const SpreadsheetTable({
    required this.sheetName,
    required this.headerRowNumber,
    required this.headers,
    required this.rows,
    this.leadingRows = const [],
  });

  /// Rows offered as the header row: the first non-empty rows of the sheet.
  static const headerChoiceRows = 20;

  /// Rows to choose the header row from: the rows above the header, the
  /// header itself (with [headers] as its cells), then data rows, about
  /// [headerChoiceRows] in all.
  List<SpreadsheetRow> get headerRowChoices {
    var header = SpreadsheetRow(rowNumber: headerRowNumber, cells: headers);
    var below = headerChoiceRows - leadingRows.length - 1;
    return [...leadingRows, header, ...rows.take(below < 1 ? 1 : below)];
  }

  /// The same sheet read with row [rowNumber] as the header row: rows above
  /// it become [leadingRows], rows below it the data rows. Null when the
  /// sheet has no non-empty row with that number. The table is as wide as
  /// the last column with text in the new header or data rows.
  SpreadsheetTable ? withHeaderRow(int rowNumber) {
    if (rowNumber == headerRowNumber) return this;
    var all = [...leadingRows, SpreadsheetRow(rowNumber: headerRowNumber, cells: headers), ...rows];
    var index = all.indexWhere((row) => row.rowNumber == rowNumber);
    if (index < 0) return null;
    int lastText(List<String> cells) {
      for (var i = cells.length - 1; i >= 0; i--) {
        if (cells[i].trim().isNotEmpty) return i;
      }
      return -1;
    }
    var width = 0;
    for (var row in all.skip(index)) {
      var last = lastText(row.cells) + 1;
      if (last > width) width = last;
    }
    List<String> sized(List<String> cells) => [for (var i = 0; i < width; i++) i < cells.length ? cells[i] : ''];
    return SpreadsheetTable(
      sheetName: sheetName,
      headerRowNumber: rowNumber,
      headers: sized(all[index].cells),
      rows: [
        for (var row in all.skip(index + 1))
          if (lastText(row.cells) >= 0) SpreadsheetRow(rowNumber: row.rowNumber, cells: sized(row.cells)),
      ],
      leadingRows: all.sublist(index < headerChoiceRows ? 0 : index - headerChoiceRows, index),
    );
  }
}

class SpreadsheetRow {
  /// Row number as Excel shows it (1-based), used in every message.
  final int rowNumber;

  /// One trimmed text per header ('' for an empty cell). Whole numbers have
  /// no trailing ".0" (799.0 -> "799"), percent-formatted numbers read as
  /// shown (0.5 -> "50%"), booleans are "TRUE"/"FALSE", dates are
  /// yyyy-mm-dd (date-times yyyy-mm-dd hh:mm) and a formula cell is "="
  /// followed by the formula.
  final List<String> cells;

  const SpreadsheetRow({
    required this.rowNumber,
    required this.cells,
  });
}

/// The columns of the import file.
enum ProductImportField {
  sku,
  title,
  category,
  subcategory,
  gender,
  price,
  discountedPrice,
  stock,
  sizes,
  colors,
  images,
  description,
  hidden,
}

class ProductImportColumn {
  final ProductImportField field;

  /// Column name, e.g. "Price". The template adds " *" to required columns.
  final String header;

  /// Must be filled in for a new product. In a row that updates an existing
  /// product (same SKU), an empty cell keeps the current value.
  final bool required;

  /// What to enter, shown in the app and in the template's Instructions sheet.
  final String help;
  final String example;

  /// Other accepted column names, already normalised with
  /// [ProductImportColumns.normalizeHeader].
  final List<String> aliases;

  const ProductImportColumn({
    required this.field,
    required this.header,
    required this.required,
    required this.help,
    required this.example,
    this.aliases = const [],
  });

  String get templateHeader => required ? '$header *' : header;
}

class ProductImportColumns {

  /// Rows read from one file at most (ERP exports have one row per size and
  /// color, so a few thousand products can be 10,000+ rows). They are saved
  /// in batches, so the size of a file only changes how long it takes.
  static const maxRows = 20000;

  /// [maxRows] as the app shows it.
  static const maxRowsLabel = '20,000';

  static const all = <ProductImportColumn>[
    ProductImportColumn(
      field: ProductImportField.sku,
      header: 'SKU',
      required: true,
      help: 'Your unique product code: letters, digits and - _ . / (up to 64). '
        'A row with an SKU that already exists updates that product.',
      example: 'BF-TSHIRT-001',
      aliases: ['skucode', 'skuid', 'productcode', 'itemcode', 'code'],
    ),
    ProductImportColumn(
      field: ProductImportField.title,
      header: 'Title',
      required: true,
      help: 'Product name shown in the store (up to 120 characters).',
      example: 'Cotton Crew T-Shirt',
      aliases: ['name', 'productname', 'producttitle', 'product'],
    ),
    ProductImportColumn(
      field: ProductImportField.category,
      header: 'Category',
      required: true,
      help: 'Category name exactly as it appears in the app.',
      example: 'T-Shirts',
      aliases: ['categoryname', 'categoryid'],
    ),
    ProductImportColumn(
      field: ProductImportField.subcategory,
      header: 'Subcategory',
      required: false,
      help: 'Optional: a subcategory of the row\'s category, by name as it appears in the app. '
        'An empty cell keeps the current subcategory.',
      example: 'Polo',
      aliases: ['subcategoryname', 'subcategoryid', 'subcat'],
    ),
    ProductImportColumn(
      field: ProductImportField.gender,
      header: 'Gender',
      required: true,
      help: 'Men, Women, Unisex, Boys, Girls or Kids.',
      example: 'Men',
    ),
    ProductImportColumn(
      field: ProductImportField.price,
      header: 'Price',
      required: true,
      help: 'Price in ₹, greater than 0.',
      example: '799',
      aliases: ['mrp', 'listprice', 'regularprice', 'originalprice'],
    ),
    ProductImportColumn(
      field: ProductImportField.discountedPrice,
      header: 'Discounted price',
      required: false,
      help: 'Sale price in ₹, lower than Price. Enter 0 to remove a discount. Empty: no discount for a new '
        'product; an existing product keeps its discount.',
      example: '599',
      aliases: ['discountprice', 'saleprice', 'offerprice', 'specialprice'],
    ),
    ProductImportColumn(
      field: ProductImportField.stock,
      header: 'Stock',
      required: false,
      help: 'Units in stock (whole number). Empty: stock is not tracked for a new product; an existing '
        'product keeps its stock.',
      example: '25',
      aliases: ['quantity', 'qty', 'inventory', 'stockquantity', 'unitsinstock'],
    ),
    ProductImportColumn(
      field: ProductImportField.sizes,
      header: 'Sizes',
      required: true,
      help: 'Sizes separated by commas (up to 60).',
      example: 'S, M, L, XL',
      aliases: ['size', 'availablesizes'],
    ),
    ProductImportColumn(
      field: ProductImportField.colors,
      header: 'Colors',
      required: true,
      help: 'Colors separated by commas (up to 8): a color name such as Black, '
        'or a name with a hex code such as "Mint #98FF98".',
      example: 'Black, Navy, Mint #98FF98',
      aliases: ['colours', 'color', 'colour'],
    ),
    ProductImportColumn(
      field: ProductImportField.images,
      header: 'Image URLs',
      required: false,
      help: 'Image links starting with https://, separated by commas or new '
        'lines (up to 8). The first one is the main photo. Empty: add photos later in the editor.',
      example: 'https://example.com/tshirt-front.jpg, https://example.com/tshirt-back.jpg',
      aliases: ['images', 'image', 'imageurl', 'imagelinks', 'imagelink', 'photos', 'photourls'],
    ),
    ProductImportColumn(
      field: ProductImportField.description,
      header: 'Description',
      required: false,
      help: 'Shown on the product page (up to 2000 characters).',
      example: 'Soft 100% cotton T-shirt with a regular fit.',
      aliases: ['details', 'productdescription'],
    ),
    ProductImportColumn(
      field: ProductImportField.hidden,
      header: 'Hidden',
      required: false,
      help: 'Yes hides the product from the store, No shows it. Empty: No for a new product; an existing '
        'product keeps its setting.',
      example: 'No',
      aliases: ['hide', 'archived'],
    ),
  ];

  static ProductImportColumn of(ProductImportField field) {
    return all.firstWhere((column) => column.field == field);
  }

  static Iterable<ProductImportColumn> get requiredColumns => all.where((column) => column.required);

  /// Column letters as spreadsheet apps show them: 0 -> "A", 26 -> "AA".
  static String letters(int index) {
    var letters = '';
    for (var number = index + 1; number > 0; number = (number - 1) ~/ 26) {
      letters = String.fromCharCode(0x41 + (number - 1) % 26) + letters;
    }
    return letters;
  }

  /// Lower-case letters and digits only, without text in brackets:
  /// "Price (₹) *" -> "price", "Image URLs" -> "imageurls".
  static String normalizeHeader(String header) {
    return header
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  /// Whether [headers] are the template's: every required column is named
  /// (any other column is ignored). Other files, e.g. ERP exports, are
  /// imported with a column matching (product_import_mapping.dart).
  static bool matchesTemplate(List<String> headers) {
    var found = {
      for (var header in headers)
        if (match(header) case var field?) field,
    };
    return requiredColumns.every((column) => found.contains(column.field));
  }

  /// The column a header names (its [ProductImportColumn.header] or an
  /// alias), or null for an unknown column.
  static ProductImportField ? match(String header) {
    var key = normalizeHeader(header);
    if (key.isEmpty) return null;
    for (var column in all) {
      if (normalizeHeader(column.header) == key || column.aliases.contains(key)) {
        return column.field;
      }
    }
    return null;
  }
}

/// What importing a row will do.
enum ProductImportAction {
  /// Creates a new product.
  create,

  /// Updates the existing product with the row's SKU.
  update,

  /// The SKU exists and the filled-in cells match the product: nothing to write.
  unchanged,

  /// The row has errors and is skipped.
  invalid,
}

class ProductImportIssue {
  /// The column the issue is about; null when it concerns the whole row.
  final ProductImportField ? field;
  final String message;

  const ProductImportIssue(this.field, this.message);
}

class ProductImportRow {
  final int rowNumber;

  /// Normalised SKU ('' when the cell is empty).
  final String sku;

  /// Title from the file, or the existing product's title when the cell is empty.
  final String title;
  final ProductImportAction action;

  /// What will be saved: a new product, or the existing product with the
  /// row's filled-in cells applied. Null for an invalid row.
  final ProductDraft ? draft;

  /// The product this row updates (update and unchanged rows).
  final ProductEntity ? existing;

  /// Columns whose value changes (update rows).
  final List<ProductImportField> changes;
  final List<ProductImportIssue> errors;

  /// Problems that do not stop the import, e.g. a possible duplicate.
  final List<ProductImportIssue> warnings;

  /// Column-matched files whose rows are grouped into products: the file
  /// rows (row numbers) this product was made from, in file order, the
  /// first one being [rowNumber]. Empty for a product made from one row.
  final List<int> sourceRows;

  /// The grouped rows have different prices; the lowest one is used.
  final bool priceVaries;

  const ProductImportRow({
    required this.rowNumber,
    required this.sku,
    required this.title,
    required this.action,
    this.draft,
    this.existing,
    this.changes = const [],
    this.errors = const [],
    this.warnings = const [],
    this.sourceRows = const [],
    this.priceVaries = false,
  });

  bool get isImportable =>
    draft != null && (action == ProductImportAction.create || action == ProductImportAction.update);

  /// Number of file rows this product was made from (1 for an ungrouped row).
  int get sourceRowCount => sourceRows.length > 1 ? sourceRows.length : 1;

  /// A copy with [draft] replaced (e.g. a new category's real id); the other
  /// values are kept.
  ProductImportRow withDraft(ProductDraft draft) => ProductImportRow(
    rowNumber: rowNumber,
    sku: sku,
    title: title,
    action: action,
    draft: draft,
    existing: existing,
    changes: changes,
    errors: errors,
    warnings: warnings,
    sourceRows: sourceRows,
    priceVaries: priceVaries,
  );
}

class ProductImportPlan {
  final String fileName;
  final String sheetName;

  /// Whether rows with an existing SKU update that product (otherwise they
  /// are invalid).
  final bool updateExisting;

  /// Problems with the whole file, e.g. missing required columns or too many
  /// rows. Nothing can be imported while there are any.
  final List<String> fileErrors;

  /// Information that does not block the import, e.g. ignored columns.
  final List<String> notices;
  final List<ProductImportRow> rows;

  /// Column-matched (non-template) files: the data rows read from the file,
  /// before rows were grouped into products. Null for the template.
  final int ? sourceRowCount;

  /// Categories the column matching creates ("New category ..."), with
  /// provisional ids ([ProductImportCategories.isNew]); they are created
  /// when the import starts, and the rows' drafts point at these ids until
  /// then.
  final List<CategoryEntity> newCategories;

  const ProductImportPlan({
    required this.fileName,
    required this.sheetName,
    required this.updateExisting,
    required this.fileErrors,
    required this.notices,
    required this.rows,
    this.sourceRowCount,
    this.newCategories = const [],
  });

  /// Made with a column matching instead of the template's columns.
  bool get isMapped => sourceRowCount != null;

  int _count(ProductImportAction action) => rows.where((row) => row.action == action).length;

  int get createCount => _count(ProductImportAction.create);
  int get updateCount => _count(ProductImportAction.update);
  int get unchangedCount => _count(ProductImportAction.unchanged);
  int get invalidCount => _count(ProductImportAction.invalid);
  int get warningCount => rows.where((row) => row.warnings.isNotEmpty).length;

  /// Grouped products whose rows had different prices (the lowest is used).
  int get priceVariesCount => rows.where((row) => row.priceVaries).length;

  /// Rows that will be written, in file order.
  List<ProductImportRow> get importableRows => fileErrors.isNotEmpty
    ? const []
    : rows.where((row) => row.isImportable).toList();

  bool get canImport => importableRows.isNotEmpty;
}

/// Store data needed to plan an import.
class ProductImportContext {
  final List<CategoryEntity> categories;

  /// Every product, including hidden ones, to find existing SKUs.
  final List<ProductEntity> products;

  const ProductImportContext({
    required this.categories,
    required this.products,
  });
}

/// Called while importing with the number of rows written or failed so far.
typedef ProductImportProgress = void Function(int done, int total);

class ProductImportOutcome {
  final int rowNumber;
  final String sku;
  final String title;

  /// [ProductImportAction.create] or [ProductImportAction.update].
  final ProductImportAction action;
  final String productId;

  /// Null when the row was saved, otherwise why it failed.
  final String ? error;

  const ProductImportOutcome({
    required this.rowNumber,
    required this.sku,
    required this.title,
    required this.action,
    required this.productId,
    this.error,
  });

  bool get succeeded => error == null;
}

class ProductImportResult {
  /// One outcome per imported row, in file order.
  final List<ProductImportOutcome> outcomes;

  /// Categories created for this import, by their provisional id in the
  /// plan ([ProductImportPlan.newCategories]).
  final Map<String, CategoryEntity> createdCategories;

  const ProductImportResult(this.outcomes, {this.createdCategories = const {}});

  ProductImportResult withCreatedCategories(Map<String, CategoryEntity> categories) =>
    ProductImportResult(outcomes, createdCategories: categories);

  int get created => outcomes.where((o) => o.succeeded && o.action == ProductImportAction.create).length;
  int get updated => outcomes.where((o) => o.succeeded && o.action == ProductImportAction.update).length;
  int get failed => outcomes.where((o) => !o.succeeded).length;
  List<ProductImportOutcome> get failures => outcomes.where((o) => !o.succeeded).toList();
}
