import 'package:dartz/dartz.dart';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_values.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

import 'csv_reader.dart';
import 'spreadsheet_table_builder.dart';
import 'xlsx_reader.dart';
import 'xlsx_writer.dart';

/// Reads .xlsx and .csv import files and builds the .xlsx template.
///
/// .xlsx files are read with [XlsxReader] (package:archive + package:xml),
/// which copes with the files Excel, Google Sheets, LibreOffice and export
/// tools write. The `excel` package refuses some of them (absolute part
/// paths, prefixed XML namespaces, number formats it does not know, a
/// missing styles part), skips cells without references and reads strings
/// saved as "str" cells as formulas, so it is only a second attempt when
/// [XlsxReader] fails or finds no text. .csv files are read with
/// [CsvReader]. The content decides the format, so a CSV file saved with an
/// .xlsx name (or the other way round) is still read. Reading runs in a
/// background isolate unless [runInBackground] is false.
class ExcelProductSpreadsheetCodec extends ProductSpreadsheetCodec {

  /// False runs [read] on the calling isolate, e.g. inside widget tests,
  /// whose fake clock never delivers results from another isolate.
  final bool runInBackground;

  ExcelProductSpreadsheetCodec({this.runInBackground = true});

  static const xlsxUnreadable = 'This Excel file could not be read. Open it in Excel or Google Sheets, '
    'save it as .xlsx (or download it as .csv) and try again.';
  static const csvUnreadable = 'This CSV file could not be read. Open it in Excel or Google Sheets, '
    'download it as .csv again (or save it as .xlsx) and try again.';
  static const oldOrProtected = 'This file is an old Excel (.xls) file or is protected with a password. '
    'Open it in Excel, remove the password if it has one, save it as Excel Workbook (.xlsx) and try again.';
  static const emptyFile = 'The file is empty. Fill in the Products sheet, one product per row, and try again.';
  static const emptyProductsSheet = 'The Products sheet is empty. Put the column names in its first row, '
    'add one product per row and try again.';

  @override
  Future<Either<String, SpreadsheetTable>> read(SpreadsheetFile file) async {
    try {
      if (!runInBackground) return readProductSpreadsheet(file);
      return await compute(readProductSpreadsheet, file, debugLabel: 'Read product spreadsheet');
    } catch (error) {
      debugPrint('Bulk upload: reading ${file.fileName} failed: $error');
      return Left(file.extension == 'csv' ? csvUnreadable : xlsxUnreadable);
    }
  }

  @override
  Future<Either<String, Uint8List>> buildTemplate(List<CategoryEntity> categories) async {
    try {
      return Right(XlsxWriter.write(ProductTemplate.sheets(categories)));
    } catch (error) {
      debugPrint('Bulk upload: building the template failed: $error');
      return const Left('The template could not be created. Please try again.');
    }
  }

  /// Text of an `excel` package cell, as [SpreadsheetRow.cells] describes.
  /// [formatCode] is the cell's number format: a number in a percent format
  /// reads as Excel shows it ("50%").
  static String cellText(CellValue ? value, {String ? formatCode}) {
    if (formatCode != null && XlsxReader.isPercentFormat(formatCode)) {
      if (value is IntCellValue) return XlsxNumbers.percent(value.value);
      if (value is DoubleCellValue) return XlsxNumbers.percent(value.value);
    }
    return switch (value) {
      null => '',
      TextCellValue() => value.value.toString(),
      IntCellValue() => value.value.toString(),
      DoubleCellValue() => XlsxNumbers.plain(value.value),
      BoolCellValue() => value.value ? 'TRUE' : 'FALSE',
      DateCellValue() => XlsxNumbers.date(DateTime.utc(value.year, value.month, value.day)),
      DateTimeCellValue() => '${XlsxNumbers.date(value.asDateTimeUtc())} ${XlsxNumbers.time(value.asDateTimeUtc())}',
      TimeCellValue() => XlsxNumbers.time(DateTime.utc(2000, 1, 1, value.hour, value.minute, value.second)),
      FormulaCellValue() => '=${value.formula}',
    };
  }
}

/// Reads [file] into a table; every failure is a user-facing `Left`.
/// Top-level so that it can run in a background isolate.
Either<String, SpreadsheetTable> readProductSpreadsheet(SpreadsheetFile file) {
  var bytes = file.bytes;
  var csv = file.extension == 'csv';
  try {
    // The content decides, so a file saved or renamed with the other
    // extension is still read.
    if (_isZip(bytes)) return _readXlsx(file);
    if (_isOle2(bytes)) return const Left(ExcelProductSpreadsheetCodec.oldOrProtected);
    if (CsvReader.looksLikeText(bytes)) return _readCsv(file);
    return Left(csv ? ExcelProductSpreadsheetCodec.csvUnreadable : ExcelProductSpreadsheetCodec.xlsxUnreadable);
  } on SpreadsheetReadException catch (error) {
    return Left(error.message);
  } catch (error) {
    debugPrint('Bulk upload: ${file.fileName} could not be read: $error');
    return Left(csv ? ExcelProductSpreadsheetCodec.csvUnreadable : ExcelProductSpreadsheetCodec.xlsxUnreadable);
  }
}

Either<String, SpreadsheetTable> _readCsv(SpreadsheetFile file) {
  var name = file.fileName.split(RegExp(r'[/\\]')).last;
  var dot = name.lastIndexOf('.');
  var sheetName = dot > 0 ? name.substring(0, dot) : (name.isEmpty ? 'CSV' : name);
  var table = SpreadsheetTableBuilder.build(sheetName, CsvReader.read(file.bytes));
  return table == null ? const Left(ExcelProductSpreadsheetCodec.emptyFile) : Right(table);
}

Either<String, SpreadsheetTable> _readXlsx(SpreadsheetFile file) {
  Either<String, SpreadsheetTable> ? empty;
  try {
    var result = _readWithXlsxReader(file.bytes);
    if (result.isRight()) return result;
    // No text found: the excel package gets a chance in case this reader
    // missed something.
    empty = result;
  } on SpreadsheetReadException {
    rethrow;
  } catch (error) {
    debugPrint('Bulk upload: reading ${file.fileName} as a workbook failed ($error), trying the excel package.');
  }
  try {
    var result = readXlsxWithExcelPackage(file.bytes);
    return result.isRight() ? result : (empty ?? result);
  } on SpreadsheetReadException {
    rethrow;
  } catch (error) {
    if (empty != null) return empty;
    debugPrint('Bulk upload: the excel package could not read ${file.fileName} either: $error');
    return const Left(ExcelProductSpreadsheetCodec.xlsxUnreadable);
  }
}

/// The sheet named "Products" (any case) when there is one, otherwise the
/// first sheet with any text (visible sheets first).
Either<String, SpreadsheetTable> _readWithXlsxReader(Uint8List bytes) {
  var reader = XlsxReader(bytes);
  var named = reader.sheets.where((sheet) => _isProductsSheet(sheet.name)).firstOrNull;
  if (named != null) {
    var table = SpreadsheetTableBuilder.build(named.name, reader.rows(named));
    return table == null ? const Left(ExcelProductSpreadsheetCodec.emptyProductsSheet) : Right(table);
  }
  var ordered = [...reader.sheets.where((sheet) => !sheet.hidden), ...reader.sheets.where((sheet) => sheet.hidden)];
  for (var sheet in ordered) {
    var table = SpreadsheetTableBuilder.build(sheet.name, reader.rows(sheet));
    if (table != null) return Right(table);
  }
  if (reader.sheets.isEmpty) throw const FormatException('The workbook lists no worksheets.');
  return const Left(ExcelProductSpreadsheetCodec.emptyFile);
}

/// The second attempt for .xlsx files: the same sheet choice with the `excel`
/// package.
@visibleForTesting
Either<String, SpreadsheetTable> readXlsxWithExcelPackage(Uint8List bytes) {
  // The excel package inflates every part in full, whatever its size.
  XlsxReader.checkSizes(bytes);
  var excel = Excel.decodeBytes(bytes);
  var sheets = excel.tables;
  Iterable<RawSheetRow> rowsOf(Sheet sheet) sync* {
    var rows = sheet.rows;
    for (var r = 0; r < rows.length; r++) {
      var cells = <int, String>{};
      for (var c = 0; c < rows[r].length; c++) {
        var cell = rows[r][c];
        var text = ExcelProductSpreadsheetCodec.cellText(cell?.value, formatCode: cell?.cellStyle?.numberFormat.formatCode);
        if (text.trim().isNotEmpty) cells[c] = text;
      }
      if (cells.isNotEmpty) yield RawSheetRow(r + 1, cells);
    }
  }

  var named = sheets.keys.where(_isProductsSheet).firstOrNull;
  if (named != null) {
    var table = SpreadsheetTableBuilder.build(named, rowsOf(sheets[named]!));
    return table == null ? const Left(ExcelProductSpreadsheetCodec.emptyProductsSheet) : Right(table);
  }
  for (var entry in sheets.entries) {
    var table = SpreadsheetTableBuilder.build(entry.key, rowsOf(entry.value));
    if (table != null) return Right(table);
  }
  return const Left(ExcelProductSpreadsheetCodec.emptyFile);
}

bool _isProductsSheet(String name) => name.trim().toLowerCase() == 'products';

/// Zip archives (.xlsx) start with "PK\x03\x04".
bool _isZip(Uint8List bytes) =>
  bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04;

/// Compound files: old .xls workbooks and password-protected .xlsx files.
bool _isOle2(Uint8List bytes) =>
  bytes.length >= 8 && bytes[0] == 0xD0 && bytes[1] == 0xCF && bytes[2] == 0x11 && bytes[3] == 0xE0 &&
  bytes[4] == 0xA1 && bytes[5] == 0xB1 && bytes[6] == 0x1A && bytes[7] == 0xE1;

/// Content of the downloadable template.
class ProductTemplate {
  static const productsSheet = 'Products';
  static const instructionsSheet = 'Instructions';

  /// Rows of the Products sheet that get drop-down lists (the header plus
  /// the most rows one file may have).
  static const _listRows = ProductImportColumns.maxRows + 1;

  static List<XlsxSheet> sheets(List<CategoryEntity> categories) {
    var columns = ProductImportColumns.all;
    var topLevel = CategoryTree.topLevel(categories);
    var subcategories = [for (var category in categories) if (!topLevel.contains(category)) category];
    var instructions = <List<XlsxCell ?>>[];
    // Single lines are not wrapped: column A is narrow, and unwrapped text
    // runs on over the empty cells to its right. Keep them short enough to
    // read without scrolling (about 120 characters).
    void line(String text, [XlsxStyle style = XlsxStyle.normal]) => instructions.add([XlsxCell(text, style)]);
    void blank() => instructions.add(const []);

    instructions.add([const XlsxCell('How to upload products', XlsxStyle.title)]);
    line('1. Fill in the Products sheet: one product per row. Keep the column names in row 1.');
    line('2. SKU is required in every row: it is your own product code, and each SKU can be used only once.');
    line('3. A row whose SKU is already in your catalog updates that product: its empty cells keep the '
      'current values.');
    line('4. A row with a new SKU adds a new product. Columns marked * must be filled in for new products.');
    line('5. Up to ${ProductImportColumns.maxRowsLabel} products per file. Save it as Excel (.xlsx), or in Google '
      'Sheets use File > Download > .xlsx or .csv.');
    line('6. Google Sheets app on a phone: tap the three-dot menu > Share & export > Save as > Excel (.xlsx), then '
      'upload that copy.');
    line('7. In the app, open Products, tap the upload icon (Bulk upload) and choose the file. Nothing is saved '
      'until you confirm.');
    line('8. Image links are optional. When used, they must start with https:// and open the image itself.');
    line('9. Type values, not formulas. To turn formulas into values, copy the column and use Paste special > '
      'Values only.');
    blank();

    instructions.add([
      const XlsxCell('Column', XlsxStyle.header),
      const XlsxCell('Required', XlsxStyle.header),
      const XlsxCell('What to enter', XlsxStyle.header),
      const XlsxCell('Example', XlsxStyle.header),
    ]);
    for (var column in columns) {
      var required = column.field == ProductImportField.sku
        ? 'Always'
        : column.required ? 'For new products' : 'Optional';
      // The store's own first category is a better example than a made-up one.
      var example = switch (column.field) {
        ProductImportField.category when topLevel.isNotEmpty => topLevel.first.title.trim(),
        ProductImportField.subcategory when subcategories.isNotEmpty => subcategories.first.title.trim(),
        _ => column.example,
      };
      instructions.add([
        XlsxCell(column.templateHeader, XlsxStyle.bold),
        XlsxCell(required, XlsxStyle.wrap),
        XlsxCell(column.help, XlsxStyle.wrap),
        XlsxCell(example, XlsxStyle.wrap),
      ]);
    }
    blank();

    instructions.add([const XlsxCell('Categories', XlsxStyle.bold)]);
    String ? categoryList;
    if (topLevel.isEmpty) {
      line('No categories yet. Add them in the Categories section of the app first.');
    } else {
      line('Use the category name (or its id) exactly as listed.');
      instructions.add([const XlsxCell('Name', XlsxStyle.header), const XlsxCell('Id', XlsxStyle.header)]);
      var first = instructions.length + 1;
      for (var category in topLevel) {
        instructions.add([XlsxCell(category.title.trim()), XlsxCell(category.categoryId)]);
      }
      categoryList = '$instructionsSheet!\$A\$$first:\$A\$${instructions.length}';
    }
    blank();

    if (subcategories.isNotEmpty) {
      instructions.add([const XlsxCell('Subcategories', XlsxStyle.bold)]);
      line('Optional. Use a subcategory of the row\'s category, by name (or id) as listed.');
      instructions.add([
        const XlsxCell('Category', XlsxStyle.header),
        const XlsxCell('Subcategory', XlsxStyle.header),
        const XlsxCell('Id', XlsxStyle.header),
      ]);
      for (var parent in topLevel) {
        for (var category in CategoryTree.childrenOf(parent.categoryId, categories)) {
          instructions.add([
            XlsxCell(parent.title.trim()),
            XlsxCell(category.title.trim()),
            XlsxCell(category.categoryId),
          ]);
        }
      }
      blank();
    }

    instructions.add([const XlsxCell('Colors you can use without a hex code', XlsxStyle.bold)]);
    instructions.add([const XlsxCell('Name', XlsxStyle.header), const XlsxCell('Hex code', XlsxStyle.header)]);
    for (var (name, rgb) in ProductImportColors.all) {
      var hex = rgb.map((channel) => channel.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
      instructions.add([XlsxCell(name), XlsxCell('#$hex')]);
    }
    // An example that is not in the list above.
    line('Any other color: write its name and a hex code, e.g. "Rani Pink #E0218A".');

    String columnOf(ProductImportField field) =>
      XlsxWriter.columnName(columns.indexWhere((column) => column.field == field));
    String range(ProductImportField field) => '${columnOf(field)}2:${columnOf(field)}$_listRows';

    return [
      XlsxSheet(
        name: productsSheet,
        rows: [
          [
            for (var column in columns)
              XlsxCell(column.templateHeader, column.required ? XlsxStyle.requiredHeader : XlsxStyle.header),
          ],
        ],
        columnWidths: [for (var column in columns) _widths[column.field] ?? 14],
        columnStyles: [for (var column in columns) _numeric.contains(column.field) ? null : XlsxStyle.text],
        frozenRows: 1,
        validations: [
          if (categoryList != null) XlsxListValidation(range(ProductImportField.category), categoryList),
          XlsxListValidation(
            range(ProductImportField.gender),
            '"${[for (var code in ProductGender.values) ProductGender.label(code)].join(',')}"',
          ),
          XlsxListValidation(range(ProductImportField.hidden), '"Yes,No"'),
        ],
      ),
      XlsxSheet(
        name: instructionsSheet,
        rows: instructions,
        columnWidths: const [24, 18, 70, 44],
      ),
    ];
  }

  static const _numeric = {
    ProductImportField.price,
    ProductImportField.discountedPrice,
    ProductImportField.stock,
  };

  static const _widths = <ProductImportField, double>{
    ProductImportField.sku: 18,
    ProductImportField.title: 32,
    ProductImportField.category: 18,
    ProductImportField.subcategory: 18,
    ProductImportField.gender: 11,
    ProductImportField.price: 12,
    ProductImportField.discountedPrice: 18,
    ProductImportField.stock: 10,
    ProductImportField.sizes: 18,
    ProductImportField.colors: 28,
    ProductImportField.images: 50,
    ProductImportField.description: 40,
    ProductImportField.hidden: 10,
  };
}
