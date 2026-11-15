import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:babli_fashion/data/admin/bulk/csv_reader.dart';
import 'package:babli_fashion/data/admin/bulk/excel_product_spreadsheet_codec.dart';
import 'package:babli_fashion/data/admin/bulk/spreadsheet_table_builder.dart';
import 'package:babli_fashion/data/admin/bulk/xlsx_reader.dart';
import 'package:babli_fashion/data/admin/bulk/xlsx_writer.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_planner.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_values.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'support/admin_test_support.dart';

Uint8List fixture(String name) => File('test/fixtures/import/$name').readAsBytesSync();

final categories = [
  CategoryEntity(categoryId: 'jeans', title: 'Jeans', image: ''),
  CategoryEntity(categoryId: 'sarees', title: 'Sarees', image: ''),
  CategoryEntity(categoryId: 'shirts', title: 'Shirts', image: ''),
  CategoryEntity(categoryId: 't-shirts', title: 'T-Shirts', image: ''),
];

/// Reads on the test isolate (the background path has its own test).
final codec = ExcelProductSpreadsheetCodec(runInBackground: false);

Future<SpreadsheetTable> readTable(String fileName, Uint8List bytes) async {
  return valueOf(await codec.read(SpreadsheetFile(fileName: fileName, bytes: bytes)));
}

Future<String> readError(String fileName, Uint8List bytes) async {
  return errorOf(await codec.read(SpreadsheetFile(fileName: fileName, bytes: bytes)));
}

Future<SpreadsheetTable> readCsv(String text, {String fileName = 'products.csv'}) {
  return readTable(fileName, Uint8List.fromList(utf8.encode(text)));
}

Map<int, List<String>> rowsByNumber(SpreadsheetTable table) => {for (var row in table.rows) row.rowNumber: row.cells};

ProductImportPlan plan(SpreadsheetTable table) {
  var next = 0;
  return ProductImportPlanner.plan(
    table: table,
    fileName: 'file',
    context: ProductImportContext(categories: categories, products: const []),
    updateExisting: true,
    newProductId: () => 'id-${++next}',
  );
}

Map<String, String> unzip(Uint8List bytes) {
  return {
    for (var file in ZipDecoder().decodeBytes(bytes).files)
      if (file.isFile) file.name: utf8.decode(file.content as List<int>),
  };
}

const mainNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const relNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const pkgNs = 'http://schemas.openxmlformats.org/package/2006/relationships';

String inline(String ref, String text) => '<c r="$ref" t="inlineStr"><is><t>$text</t></is></c>';

/// The parts of a hand-built workbook: the worksheets [sheets] (name -> the
/// XML inside sheetData) in order, and [styles] (the XML inside styleSheet).
Map<String, String> workbookParts(Map<String, String> sheets, {String ? styles}) {
  var names = sheets.keys.toList();
  return {
    '_rels/.rels': '<Relationships xmlns="$pkgNs"><Relationship Id="rId1" Type="$relNs/officeDocument" '
      'Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<workbook xmlns="$mainNs" xmlns:r="$relNs"><sheets>'
      '${[for (var i = 0; i < names.length; i++) '<sheet name="${names[i]}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<Relationships xmlns="$pkgNs">'
      '${[for (var i = 0; i < names.length; i++) '<Relationship Id="rId${i + 1}" Type="$relNs/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'].join()}'
      '${styles == null ? '' : '<Relationship Id="rIdStyles" Type="$relNs/styles" Target="styles.xml"/>'}'
      '</Relationships>',
    for (var i = 0; i < names.length; i++)
      'xl/worksheets/sheet${i + 1}.xml': '<worksheet xmlns="$mainNs"><sheetData>${sheets[names[i]]}</sheetData></worksheet>',
    if (styles != null) 'xl/styles.xml': '<styleSheet xmlns="$mainNs">$styles</styleSheet>',
  };
}

/// [parts] zipped. [deflated] parts are raw deflate data, stored as given
/// with the uncompressed size their zip headers declare.
Uint8List zipParts(Map<String, String> parts, {Map<String, (List<int>, int)> deflated = const {}}) {
  var archive = Archive();
  parts.forEach((name, text) {
    var bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  deflated.forEach((name, part) {
    var (data, size) = part;
    archive.addFile(ArchiveFile(name, size, Uint8List.fromList(data), ArchiveFile.DEFLATE)..crc32 = 0);
  });
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

/// Raw deflate data of [text] (native zlib: quick even for 40 MB).
List<int> deflate(String text) => ZLibCodec(raw: true).encode(utf8.encode(text));

/// At least [length] characters of XML comments that deflate about 250
/// times (repeated 1 KB blocks rather than one repeated character, which
/// inflates slowly).
String filler(int length) {
  var random = Random(7);
  var block = '<!--${String.fromCharCodes([for (var i = 0; i < 1017; i++) 0x61 + random.nextInt(26)])}-->';
  return block * (length ~/ block.length + 1);
}

void main() {
  group('xlsx files from other writers', () {
    test('ExcelJS: sheet chosen by name, title row, empty rows, rich text, formats, formula, booleans, dates', () async {
      var table = await readTable('october.xlsx', fixture('exceljs_products.xlsx'));
      expect(table.sheetName, 'products');
      expect(table.headerRowNumber, 3);
      expect(table.headers, [
        'SKU *', 'Title *', 'Category *', 'Gender *', 'Price (Rs) *', 'Discounted price', 'Stock', 'Sizes *',
        'Colors *', 'Image URLs *', 'Description', 'Hidden', 'Added on', 'Barcode',
      ]);
      expect(rowsByNumber(table), {
        4: ['bf-tee-001', 'Cotton Crew T-Shirt', 'T-Shirts', 'Men', '799', '599', '25', 'S, M, L', 'Black, Mint #98FF98',
          'https://example.com/tee-front.jpg\nhttps://example.com/tee-back.jpg', 'Soft cotton', 'TRUE', '2026-10-01',
          '8901234567890'],
        6: ['BF-POLO-002', 'Polo Shirt', 'Shirts', 'Women', '1299.5', '=E6*0.8', '0', 'M', '#FF0000',
          'https://example.com/polo.jpg', '', 'FALSE', '2026-10-01 10:30', '0.000123'],
        7: ['BF-JEANS-003', 'Slim Jeans', 'Jeans', 'Men', '2499', '₹1,999', '12', '30', 'Navy',
          'https://example.com/jeans.jpg', 'Stretch denim, mid rise.', 'No', '', ''],
      });

      var planned = plan(table);
      expect(planned.fileErrors, isEmpty);
      expect(planned.notices, ['These columns are not used and were ignored: "Added on", "Barcode".']);
      expect(planned.rows.map((row) => row.action), [
        ProductImportAction.create,
        ProductImportAction.invalid,
        ProductImportAction.create,
      ]);
      expect(planned.rows[0].draft!.archived, isTrue);
      expect(planned.rows[0].draft!.images, hasLength(2));
      expect(planned.rows[1].errors.single.field, ProductImportField.discountedPrice);
      expect(planned.rows[2].draft!.discountedPrice, 1999);
      expect(planned.rows[2].draft!.sizes, ['30']);
    });

    test('SheetJS: plain strings saved as "str" cells stay text, the formula is kept, booleans', () async {
      var bytes = fixture('sheetjs_products.xlsx');
      var table = await readTable('export.xlsx', bytes);
      expect(table.sheetName, 'Products');
      expect(table.headerRowNumber, 1);
      // The fixture has the template's columns from before the Subcategory column.
      expect(table.headers, [
        for (var column in ProductImportColumns.all)
          if (column.field != ProductImportField.subcategory) column.header,
      ]);
      expect(rowsByNumber(table), {
        2: ['BF-S-001', 'Linen Shirt', 'Shirts', 'M', '1499', '0', '10', 'M, L', 'White', 'https://example.com/linen.jpg',
          'Breathable "linen" & cotton <blend>', 'no'],
        4: ['BF-S-002', 'Kurta', 'Shirts', 'F', '999.99', '=E4*0.9', '', 'S;M;L', 'Maroon, Gold',
          'https://example.com/kurta.jpg', 'Festive', 'TRUE'],
      });

      // Why the excel package is only the second attempt: it refuses the
      // number format list SheetJS writes (numFmtId 56).
      expect(() => Excel.decodeBytes(bytes), throwsA(anything));
    });

    test('hand-made: prefixed namespaces, absolute part paths, cells without references, inline rich text, '
        'phonetic runs, escapes, error cells, shared formulas, accounting and [Red] formats', () async {
      var bytes = fixture('handmade_products.xlsx');
      var table = await readTable('erp-export.xlsx', bytes);
      expect(table.sheetName, 'PRODUCTS');
      expect(table.headerRowNumber, 1);
      expect(table.headers, [
        'SKU', 'Title', 'Category', 'Gender', 'Price', 'Sale price', 'Stock', 'Sizes', 'Colors', 'Image URLs',
        'Description', 'Hidden', '', 'Notes',
      ]);
      expect(rowsByNumber(table), {
        2: ['BF-SAREE-01', 'Silk Saree', 'Sarees', 'Women', '4999', '=E2*0.9', '#N/A', 'Free Size', 'Red #B91C1C',
          'https://example.com/saree.jpg', 'Line one\nLine two', 'FALSE', '', ''],
        4: ['BF-SAREE-02', 'Cotton Saree', 'Sarees', 'Women', '1999.5', '', '7', 'S, M', 'Teal',
          'https://example.com/cotton-saree.jpg', '', 'TRUE', '', 'restock soon'],
        5: ['BF-SAREE-03', 'Georgette Saree', 'sarees', 'F', '2999', '', '=G4+1', 'Free Size', 'Wine',
          'https://example.com/georgette.jpg', '', '', '', '2026-10-01'],
        6: ['BF-SAREE-04', '', '', '', '', '', '=G4+1', '', '', '', '', '', '', ''],
      });

      // The excel package cannot open this file at all.
      expect(() => Excel.decodeBytes(bytes), throwsA(anything));
    });

    test('a workbook without styles or shared strings; tiny numbers without exponent', () async {
      var bytes = fixture('minimal_no_styles.xlsx');
      var table = await readTable('minimal.xlsx', bytes);
      expect(table.sheetName, 'Sheet One');
      expect(table.headers, ['SKU', 'Stock', 'Price']);
      expect(table.rows.single.cells, ['BF-001', '5', '0.00000012']);
      expect(() => Excel.decodeBytes(bytes), throwsA(anything));
    });

    test('the excel package fallback reads the same table from a file the excel package wrote', () async {
      var excel = Excel.createExcel();
      var sheet = excel['Products'];
      sheet.appendRow([TextCellValue('Price list')]);
      sheet.appendRow([TextCellValue('SKU *'), TextCellValue('Title'), TextCellValue('Price'), TextCellValue('Stock'),
        TextCellValue('Hidden'), TextCellValue('Added')]);
      sheet.appendRow([TextCellValue(' bf-1 '), TextCellValue('Tee'), const DoubleCellValue(799.5), const IntCellValue(3),
        const BoolCellValue(true), const DateCellValue(year: 2026, month: 10, day: 1)]);
      sheet.appendRow([TextCellValue('BF-2'), TextCellValue('Shirt'), const DoubleCellValue(1299.0), null,
        const BoolCellValue(false), null]);
      var bytes = Uint8List.fromList(excel.encode()!);

      var viaExcel = valueOf(readXlsxWithExcelPackage(bytes));
      var viaReader = await readTable('excel.xlsx', bytes);
      expect(viaExcel.sheetName, 'Products');
      expect(viaExcel.headerRowNumber, 2);
      expect(viaExcel.headers, ['SKU *', 'Title', 'Price', 'Stock', 'Hidden', 'Added']);
      expect(rowsByNumber(viaExcel), {
        3: ['bf-1', 'Tee', '799.5', '3', 'TRUE', '2026-10-01'],
        4: ['BF-2', 'Shirt', '1299', '', 'FALSE', ''],
      });
      expect(viaReader.sheetName, viaExcel.sheetName);
      expect(viaReader.headerRowNumber, viaExcel.headerRowNumber);
      expect(viaReader.headers, viaExcel.headers);
      expect(rowsByNumber(viaReader), rowsByNumber(viaExcel));
    });

    test('reading in a background isolate works under flutter test', () async {
      var result = await ExcelProductSpreadsheetCodec().read(
        SpreadsheetFile(fileName: 'export.xlsx', bytes: fixture('sheetjs_products.xlsx')),
      );
      expect(valueOf(result).rows, hasLength(2));
      var failure = await ExcelProductSpreadsheetCodec().read(
        SpreadsheetFile(fileName: 'broken.xlsx', bytes: Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3])),
      );
      expect(errorOf(failure), ExcelProductSpreadsheetCodec.xlsxUnreadable);
    });
  });

  group('csv', () {
    test('Excel "CSV UTF-8" with semicolons: BOM, CRLF, quoted separators, doubled quotes, line breaks', () async {
      var table = await readTable('semicolon_bom.csv', fixture('semicolon_bom.csv'));
      expect(table.sheetName, 'semicolon_bom');
      expect(table.headers, ['SKU', 'Title', 'Category', 'Gender', 'Price', 'Sizes', 'Colors', 'Image URLs', 'Description']);
      expect(rowsByNumber(table), {
        2: ['BF-C-001', 'Cotton; Linen Shirt', 'Shirts', 'Men', '1.499', 'M, L', 'White', 'https://example.com/a.jpg',
          'Line one\nLine "two"'],
        3: ['BF-C-002', 'Kurta', 'Shirts', 'Women', '999', 'S', 'Maroon', 'https://example.com/b.jpg', ''],
      });
    });

    test('comma separated with quotes, multi-line cells and LF line ends', () async {
      var table = await readCsv('SKU,Title,Price,Image URLs\n'
        'BF-1,"Tee, ""classic""",799,"https://a.example/1.jpg\nhttps://a.example/2.jpg"\n'
        'BF-2, Plain tee ,"1,299",https://a.example/3.jpg\n');
      expect(table.headers, ['SKU', 'Title', 'Price', 'Image URLs']);
      expect(rowsByNumber(table), {
        2: ['BF-1', 'Tee, "classic"', '799', 'https://a.example/1.jpg\nhttps://a.example/2.jpg'],
        3: ['BF-2', 'Plain tee', '1,299', 'https://a.example/3.jpg'],
      });
    });

    test('CR-only line ends, tabs, a title row, empty lines, short and long rows', () async {
      var table = await readCsv('Product list\r\r'
        'SKU\tTitle\tStock\r'
        'BF-1\tTee\r'
        '\r'
        'BF-2\tShirt\t4\textra\r');
      expect(table.headerRowNumber, 3);
      // The value beyond the named columns is kept under an empty header.
      expect(table.headers, ['SKU', 'Title', 'Stock', '']);
      expect(rowsByNumber(table), {
        4: ['BF-1', 'Tee', '', ''],
        6: ['BF-2', 'Shirt', '4', 'extra'],
      });
    });

    test('the separator is detected from the header line, and Excel\'s sep= line is honoured', () async {
      var table = await readCsv('SKU;Title;Description\nBF-1;Tee;Soft, light, cotton, slim fit\n');
      expect(table.rows.single.cells, ['BF-1', 'Tee', 'Soft, light, cotton, slim fit']);

      table = await readCsv('sep=|\nSKU|Title\nBF-1|Tee, cotton\n');
      expect(table.headerRowNumber, 1);
      expect(table.headers, ['SKU', 'Title']);
      expect(table.rows.single.cells, ['BF-1', 'Tee, cotton']);
      expect(CsvReader.detectSeparator('a,b\n1,2'), ',');
      expect(CsvReader.detectSeparator('SKU\tTitle\tPrice\nx\ty\tz'), '\t');
    });

    test('the sep= line works with CR-only and mixed line ends', () async {
      var table = await readCsv('sep=;\rSKU;Title;Category;Gender;Price;Sizes;Colors;Image URLs\r'
        'BF-1;Shirt;Men;Men;799;S;Black;https://example.com/a.jpg\r');
      expect(table.headerRowNumber, 1);
      expect(table.headers, ['SKU', 'Title', 'Category', 'Gender', 'Price', 'Sizes', 'Colors', 'Image URLs']);
      expect(rowsByNumber(table), {
        2: ['BF-1', 'Shirt', 'Men', 'Men', '799', 'S', 'Black', 'https://example.com/a.jpg'],
      });

      table = await readCsv('"sep=;" \rSKU;Title\nBF-1;Tee, cotton\n\nBF-2;Shirt\n');
      expect(table.headerRowNumber, 1);
      expect(table.headers, ['SKU', 'Title']);
      expect(rowsByNumber(table), {2: ['BF-1', 'Tee, cotton'], 4: ['BF-2', 'Shirt']});

      // Only the hint line is removed: an empty line after it stays row 1.
      table = await readCsv('sep=,\r\n\r\nSKU,Title\r\nBF-1,Tee\r\n');
      expect(table.headerRowNumber, 2);
      expect(rowsByNumber(table), {3: ['BF-1', 'Tee']});
    });

    test('Windows-1252 bytes when the file is not UTF-8, and UTF-16 with a BOM', () async {
      var latin = Uint8List.fromList([
        ...ascii.encode('SKU,Title,Description\nBF-1,Caf'), 0xE9, ...ascii.encode(' tee,'), 0x80,
        ...ascii.encode(' 999 '), 0x93, ...ascii.encode('best'), 0x94, 0x0A,
      ]);
      var table = await readTable('old-excel.csv', latin);
      expect(table.rows.single.cells, ['BF-1', 'Café tee', '€ 999 “best”']);

      var text = 'SKU,Title\nBF-1,साड़ी\n';
      var utf16 = Uint8List.fromList([0xFF, 0xFE, for (var unit in text.codeUnits) ...[unit & 0xFF, unit >> 8]]);
      table = await readTable('unicode.csv', utf16);
      expect(table.rows.single.cells, ['BF-1', 'साड़ी']);
    });

    test('a CSV file renamed to .xlsx is read as CSV, an .xlsx file renamed to .csv as a workbook', () async {
      var table = await readTable('products.xlsx', Uint8List.fromList(utf8.encode('SKU,Title\nBF-1,Tee\n')));
      expect(table.headers, ['SKU', 'Title']);
      expect(table.rows.single.cells, ['BF-1', 'Tee']);

      table = await readTable('export.csv', fixture('sheetjs_products.xlsx'));
      expect(table.sheetName, 'Products');
      expect(table.rows, hasLength(2));
    });

    test('values in columns without a name are not dropped silently: the preview names the columns', () async {
      var table = await readCsv('SKU,Title,Category,Gender,Price,Sizes,Colors,Image URLs,,\n'
        'BF-1,Shirt,Shirts,Men,799,S,Black,https://example.com/a.jpg,https://example.com/b.jpg,Yes\n');
      expect(table.headers.skip(8), ['', '']);
      expect(table.rows.single.cells.skip(8), ['https://example.com/b.jpg', 'Yes']);

      var planned = plan(table);
      expect(planned.notices, ['Columns I, J have values but no name in row 1, so they were ignored. If you need '
        'them, type their names in row 1 (e.g. Hidden) and upload the file again.']);
      expect(planned.rows.single.draft!.images, ['https://example.com/a.jpg']);
    });

    test('a binary file named .csv', () async {
      expect(await readError('photo.csv', Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0, 1])),
        ExcelProductSpreadsheetCodec.csvUnreadable);
    });

    test('an empty CSV file', () async {
      expect(await readError('empty.csv', Uint8List.fromList(utf8.encode('\n \n,,\n'))), ExcelProductSpreadsheetCodec.emptyFile);
    });
  });

  group('unreadable files', () {
    test('random bytes, a truncated workbook and a zip that is not a workbook', () async {
      expect(await readError('noise.xlsx', Uint8List.fromList(List.generate(64, (i) => (i * 37) % 256))),
        ExcelProductSpreadsheetCodec.xlsxUnreadable);

      var workbook = fixture('exceljs_products.xlsx');
      expect(await readError('cut.xlsx', Uint8List.sublistView(workbook, 0, workbook.length ~/ 2)),
        ExcelProductSpreadsheetCodec.xlsxUnreadable);

      var archive = Archive()..addFile(ArchiveFile('notes.txt', 5, utf8.encode('hello')));
      var zip = Uint8List.fromList(ZipEncoder().encode(archive)!);
      expect(await readError('notes.xlsx', zip), ExcelProductSpreadsheetCodec.xlsxUnreadable);
    });

    test('old .xls and password-protected files say what to do', () async {
      var ole = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, ...List.filled(56, 0)]);
      expect(await readError('old.xlsx', ole), ExcelProductSpreadsheetCodec.oldOrProtected);
    });

    test('an empty Products sheet and an empty workbook', () async {
      var emptyProducts = XlsxWriter.write([
        const XlsxSheet(name: 'Notes', rows: [[XlsxCell('SKU'), XlsxCell('Title')]]),
        const XlsxSheet(name: 'Products', rows: []),
      ]);
      expect(await readError('a.xlsx', emptyProducts), ExcelProductSpreadsheetCodec.emptyProductsSheet);

      var empty = XlsxWriter.write([const XlsxSheet(name: 'Sheet1', rows: [])]);
      expect(await readError('b.xlsx', empty), ExcelProductSpreadsheetCodec.emptyFile);
    });

    test('10,000 rows are read; more than 20,000 are refused before planning', () async {
      var csv = StringBuffer('SKU,Title\n');
      for (var i = 0; i < 10000; i++) {
        csv.write('BF-$i,Tee\n');
      }
      var table = await readTable('large.csv', Uint8List.fromList(utf8.encode(csv.toString())));
      expect(table.rows, hasLength(10000));
      expect(table.rows.last.rowNumber, 10001);

      for (var i = 10000; i <= ProductImportColumns.maxRows; i++) {
        csv.write('BF-$i,Tee\n');
      }
      expect(await readError('huge.csv', Uint8List.fromList(utf8.encode(csv.toString()))),
        'The file has more than 20,000 rows. Split it into files of at most 20,000 rows and upload them one by one.');
    });
  });

  group('template', () {
    test('Products sheet first with only the header row, Instructions second, no Sheet1', () async {
      var bytes = valueOf(await codec.buildTemplate(categories));
      expect(ProductSpreadsheetCodec.templateFileName, endsWith('.xlsx'));

      var reader = XlsxReader(bytes);
      expect(reader.sheets.map((sheet) => sheet.name), ['Products', 'Instructions']);
      var productRows = reader.rows(reader.sheets.first).toList();
      expect(productRows, hasLength(1));
      expect(productRows.single.rowNumber, 1);
      expect(
        [for (var i = 0; i < ProductImportColumns.all.length; i++) productRows.single.cells[i]],
        ProductImportColumns.all.map((column) => column.templateHeader).toList(),
      );

      var parts = unzip(bytes);
      expect(parts.keys, containsAll(['[Content_Types].xml', '_rels/.rels', 'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels', 'xl/styles.xml', 'xl/sharedStrings.xml', 'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml']));
      expect(parts['xl/workbook.xml'], isNot(contains('Sheet1')));
      expect(parts['xl/workbook.xml'], contains('activeTab="0"'));
      var products = parts['xl/worksheets/sheet1.xml']!;
      // Required headers use the amber style, optional ones the grey style.
      expect(products, contains('<c r="A1" s="${XlsxStyle.requiredHeader.index}" t="s">'));
      expect(products, contains('<c r="D1" s="${XlsxStyle.header.index}" t="s">'));
      expect(products, contains('tabSelected="1"'));
      expect(products, contains('state="frozen"'));
      expect(products, contains('<col min="1" max="1" width="18.0" customWidth="1" style="${XlsxStyle.text.index}"/>'));
      expect(products, contains('<col min="6" max="6" width="12.0" customWidth="1"/>'));
      expect(products, contains('sqref="E2:E20001"><formula1>&quot;Men,Women,Unisex,Boys,Girls,Kids&quot;</formula1>'));
      expect(products, contains('sqref="C2:C20001"><formula1>Instructions!\$A\$'));
      expect(products, isNot(contains('<row r="2"')));
      for (var xml in parts.entries.where((entry) => entry.key.endsWith('.xml') || entry.key.endsWith('.rels'))) {
        expect(() => XmlDocument.parse(xml.value), returnsNormally, reason: xml.key);
      }
    });

    test('Instructions explain the rules and list every column, the categories and the colors', () async {
      var bytes = valueOf(await codec.buildTemplate(categories));
      var reader = XlsxReader(bytes);
      var texts = [
        for (var row in reader.rows(reader.sheets[1])) ...row.cells.values,
      ].join('\n');
      expect(texts, contains('How to upload products'));
      expect(texts, contains('SKU is required in every row'));
      expect(texts, contains('its empty cells keep the current values'));
      expect(texts, contains('Up to 20,000 products per file'));
      expect(texts, contains('.xlsx'));
      expect(texts, contains('.csv'));
      expect(texts, contains('https://'));
      for (var column in ProductImportColumns.all) {
        expect(texts, contains(column.templateHeader));
        expect(texts, contains(column.help));
        expect(texts, contains(column.example));
      }
      for (var category in categories) {
        expect(texts, contains(category.title));
      }
      for (var name in ProductImportColors.names) {
        expect(texts, contains(name));
      }
      expect(texts, contains('#98FF98'));
    });

    test('Instructions read well: short unwrapped rule lines, the store\'s own category as example', () async {
      var bytes = valueOf(await codec.buildTemplate(categories));
      var reader = XlsxReader(bytes);
      var rows = {for (var row in reader.rows(reader.sheets[1])) row.rowNumber: row.cells};
      var rules = [for (var number = 2; rows[number] != null; number++) rows[number]![0]!];
      expect(rules, hasLength(9));
      expect(rules.first, startsWith('1. Fill in the Products sheet'));
      // Phones: the Sheets app has no File menu, and Products shows the upload icon.
      expect(rules, contains(startsWith('6. Google Sheets app on a phone: tap the three-dot menu > Share & export')));
      expect(rules, contains(startsWith('7. In the app, open Products, tap the upload icon (Bulk upload)')));
      // Column A is narrow: unwrapped lines run on over the empty cells to
      // their right, so they must stay short.
      for (var rule in rules) {
        expect(rule.length, lessThanOrEqualTo(125), reason: rule);
      }
      var instructions = unzip(bytes)['xl/worksheets/sheet2.xml']!;
      for (var number = 2; number <= 10; number++) {
        expect(instructions, contains('<c r="A$number" t="s">'), reason: 'row $number is not wrapped');
      }

      var table = rows.values.firstWhere((cells) => cells[0] == 'Category *');
      expect(table[1], 'For new products');
      expect(table[3], categories.first.title);
      expect(rows.values.firstWhere((cells) => cells[0] == 'Stock')[1], 'Optional');
      // The example for "any other color" is not one of the listed names.
      var other = rows.values.map((cells) => cells[0] ?? '').firstWhere((text) => text.startsWith('Any other color'));
      expect(other, 'Any other color: write its name and a hex code, e.g. "Rani Pink #E0218A".');
      expect(ProductImportColors.find('Rani Pink'), isNull);
    });

    test('the unchanged template reads back as a file without products', () async {
      var bytes = valueOf(await codec.buildTemplate(categories));
      var table = await readTable(ProductSpreadsheetCodec.templateFileName, bytes);
      expect(table.sheetName, 'Products');
      expect(table.headers, ProductImportColumns.all.map((column) => column.templateHeader).toList());
      expect(table.rows, isEmpty);
      expect(plan(table).fileErrors, [
        'The file has no products. Add one product per row below the header row and upload it again.',
      ]);
    });

    test('other readers open the template: the excel package', () async {
      var bytes = valueOf(await codec.buildTemplate(categories));
      var excel = Excel.decodeBytes(bytes);
      expect(excel.tables.keys, ['Products', 'Instructions']);
      var header = excel.tables['Products']!.rows.first.map((cell) => cell?.value.toString()).toList();
      expect(header, ProductImportColumns.all.map((column) => column.templateHeader).toList());
      expect(excel.tables['Products']!.maxRows, 1);
    });

    test('without categories the template says how to add them', () async {
      var bytes = valueOf(await codec.buildTemplate(const []));
      var parts = unzip(bytes);
      expect(parts['xl/sharedStrings.xml'], contains('No categories yet.'));
      expect(parts['xl/worksheets/sheet1.xml'], isNot(contains('C2:C20001')));
    });
  });

  group('cell texts', () {
    test('every excel package cell type', () {
      String text(CellValue ? value) => ExcelProductSpreadsheetCodec.cellText(value);
      expect(text(null), '');
      expect(text(TextCellValue('Tee')), 'Tee');
      expect(text(TextCellValue.span(const TextSpan(text: 'Cotton ', children: [TextSpan(text: 'Crew')]))), 'Cotton Crew');
      expect(text(const IntCellValue(799)), '799');
      expect(text(const DoubleCellValue(799.0)), '799');
      expect(text(const DoubleCellValue(1299.5)), '1299.5');
      expect(text(const DoubleCellValue(1039.6000000000001)), '1039.6');
      expect(text(const DoubleCellValue(0.0000001)), '0.0000001');
      expect(text(const DoubleCellValue(8901234567890.0)), '8901234567890');
      expect(text(const BoolCellValue(true)), 'TRUE');
      expect(text(const BoolCellValue(false)), 'FALSE');
      expect(text(const DateCellValue(year: 2026, month: 10, day: 1)), '2026-10-01');
      expect(text(const DateTimeCellValue(year: 2026, month: 10, day: 1, hour: 10, minute: 30)), '2026-10-01 10:30');
      expect(text(const TimeCellValue(hour: 9, minute: 5, second: 7)), '09:05:07');
      expect(text(const FormulaCellValue('SUM(A1:A2)')), '=SUM(A1:A2)');
    });

    test('numbers', () {
      expect(XlsxNumbers.plain(0), '0');
      expect(XlsxNumbers.plain(-0.0), '0');
      expect(XlsxNumbers.plain(-5), '-5');
      expect(XlsxNumbers.plain(0.1 + 0.2), '0.3');
      expect(XlsxNumbers.plain(123456789.123456789), '123456789.123457');
      expect(XlsxNumbers.plain(1e16), '10000000000000000');
    });
  });

  group('table builder', () {
    RawSheetRow row(int number, List<String> cells) => RawSheetRow(number, {for (var i = 0; i < cells.length; i++) i: cells[i]});

    test('the header is the first row naming two known columns within the first 20 rows', () {
      var table = SpreadsheetTableBuilder.build('S', [
        row(1, ['Price list']),
        row(2, ['SKU', 'Notes']),
        row(4, ['SKU', 'Title']),
        row(5, ['BF-1', 'Tee', 'extra']),
      ])!;
      expect(table.headerRowNumber, 4);
      expect(table.headers, ['SKU', 'Title', '']);
      expect(table.rows.single.cells, ['BF-1', 'Tee', 'extra']);
    });

    test('columns with values but no name are kept with an empty header; empty columns on the right are not', () {
      var table = SpreadsheetTableBuilder.build('S', [
        const RawSheetRow(1, {0: 'SKU', 1: 'Title', 3: 'Stock', 6: ' '}),
        const RawSheetRow(2, {0: 'BF-1', 2: 'Yes', 3: '4', 5: 'https://example.com/b.jpg'}),
        const RawSheetRow(3, {0: 'BF-2', 1: 'Shirt'}),
      ])!;
      expect(table.headers, ['SKU', 'Title', '', 'Stock', '', '']);
      expect(rowsByNumber(table), {
        2: ['BF-1', '', 'Yes', '4', '', 'https://example.com/b.jpg'],
        3: ['BF-2', 'Shirt', '', '', '', ''],
      });
    });

    test('a value far to the right is refused instead of making every row that wide', () {
      expect(
        () => SpreadsheetTableBuilder.build('S', [
          const RawSheetRow(1, {0: 'SKU', 1: 'Title'}),
          const RawSheetRow(2, {0: 'BF-1', 1: 'Tee', 16383: 'x'}),
        ]),
        throwsA(isA<SpreadsheetReadException>().having((error) => error.message, 'message',
          'Row 2 has a value in column XFD, too far to the right. Delete it and upload the file again.')),
      );
      var widest = SpreadsheetTableBuilder.build('S', [
        const RawSheetRow(1, {0: 'SKU', 1: 'Title'}),
        const RawSheetRow(2, {0: 'BF-1', SpreadsheetTableBuilder.maxColumns - 1: 'x'}),
      ])!;
      expect(widest.headers, hasLength(SpreadsheetTableBuilder.maxColumns));
    });

    test('without such a row the first non-empty row is the header', () {
      var rows = [for (var i = 1; i <= 25; i++) row(i, ['a$i', 'b$i'])];
      var table = SpreadsheetTableBuilder.build('S', rows)!;
      expect(table.headerRowNumber, 1);
      expect(table.headers, ['a1', 'b1']);
      expect(table.rows, hasLength(24));
      expect(SpreadsheetTableBuilder.build('S', [row(3, ['Only title'])])!.rows, isEmpty);
      expect(SpreadsheetTableBuilder.build('S', [row(3, ['  '])]), isNull);
    });
  });

  group('percent formats', () {
    test('percent-formatted cells read as Excel shows them, so a price typed as 50% is refused', () async {
      // Styles: 0 General, 1 built-in 0% (id 9), 2 built-in 0.00% (id 10),
      // 3 "0%" as Google Sheets writes it, 4 an escaped % (no percentage).
      var styles = '<numFmts count="2"><numFmt numFmtId="164" formatCode="0%"/>'
        '<numFmt numFmtId="165" formatCode="0\\%"/></numFmts>'
        '<cellXfs count="5"><xf numFmtId="0"/><xf numFmtId="9"/><xf numFmtId="10"/><xf numFmtId="164"/>'
        '<xf numFmtId="165"/></cellXfs>';
      var headers = ['SKU', 'Title', 'Category', 'Gender', 'Price', 'Discounted price', 'Sizes', 'Colors', 'Image URLs',
        'Stock'];
      String product(int row, String sku, String price, String discounted, String stock) =>
        '<row r="$row">${inline('A$row', sku)}${inline('B$row', 'Kurta')}${inline('C$row', 'Shirts')}'
        '${inline('D$row', 'Women')}$price$discounted${inline('G$row', 'M')}${inline('H$row', 'Black')}'
        '${inline('I$row', 'https://example.com/$sku.jpg')}$stock</row>';
      var rows = '<row r="1">${[for (var i = 0; i < headers.length; i++) inline('${XlsxWriter.columnName(i)}1', headers[i])].join()}</row>'
        '${product(2, 'BF-1', '<c r="E2"><v>1499</v></c>', '<c r="F2" s="1"><v>0.5</v></c>', '<c r="J2" s="4"><v>12</v></c>')}'
        '${product(3, 'BF-2', '<c r="E3" s="2"><v>0.075</v></c>', '<c r="F3" s="3"><v>0.3</v></c>', '')}';
      var table = await readTable('sheet.xlsx', zipParts(workbookParts({'Products': rows}, styles: styles)));

      expect(rowsByNumber(table), {
        2: ['BF-1', 'Kurta', 'Shirts', 'Women', '1499', '50%', 'M', 'Black', 'https://example.com/BF-1.jpg', '12'],
        3: ['BF-2', 'Kurta', 'Shirts', 'Women', '7.5%', '30%', 'M', 'Black', 'https://example.com/BF-2.jpg', ''],
      });
      var planned = plan(table);
      expect(planned.rows.map((row) => row.action), [ProductImportAction.invalid, ProductImportAction.invalid]);
      expect(planned.rows[0].errors.map((issue) => issue.message), [
        'Discounted price "50%" is a percentage. Enter the sale price in rupees, e.g. 599.',
      ]);
      expect(planned.rows[1].errors.map((issue) => issue.message), [
        'Price "7.5%" is a percentage. Enter the price in rupees, e.g. 799.',
        'Discounted price "30%" is a percentage. Enter the sale price in rupees, e.g. 599.',
      ]);
    });

    test('the excel package fallback reads percent formats the same way', () async {
      var excel = Excel.createExcel();
      var sheet = excel['Products'];
      sheet.appendRow([TextCellValue('SKU'), TextCellValue('Price'), TextCellValue('Discounted price'),
        TextCellValue('Stock')]);
      sheet.appendRow([TextCellValue('BF-1'), const IntCellValue(1499), null, const IntCellValue(4)]);
      sheet.updateCell(CellIndex.indexByString('C2'), const DoubleCellValue(0.5),
        cellStyle: CellStyle(numberFormat: NumFormat.standard_9));
      sheet.updateCell(CellIndex.indexByString('D2'), const DoubleCellValue(0.125),
        cellStyle: CellStyle(numberFormat: NumFormat.custom(formatCode: '0.0%')));
      var bytes = Uint8List.fromList(excel.encode()!);

      var viaExcel = valueOf(readXlsxWithExcelPackage(bytes));
      var viaReader = await readTable('excel.xlsx', bytes);
      expect(viaExcel.rows.single.cells, ['BF-1', '1499', '50%', '12.5%']);
      expect(viaReader.rows.single.cells, viaExcel.rows.single.cells);
    });

    test('which number formats are percentages', () {
      for (var code in ['0%', '0.00%', '#,##0.0%', '[Red]0%', '0%;[Red]-0%', '[\$-409]0.0%']) {
        expect(XlsxReader.isPercentFormat(code), isTrue, reason: code);
      }
      for (var code in ['General', '0', '#,##0.00', '0\\%', '0"%"', '0_%', '0*%', 'dd-mm-yyyy', '0;"%"0']) {
        expect(XlsxReader.isPercentFormat(code), isFalse, reason: code);
      }
      expect(XlsxNumbers.percent(0.5), '50%');
      expect(XlsxNumbers.percent(0.075), '7.5%');
      expect(XlsxNumbers.percent(1), '100%');
    });
  });

  group('size limits', () {
    test('a part is never inflated past the limit, whatever size the zip headers declare', () async {
      var sheet = '<worksheet xmlns="$mainNs"><sheetData><row r="1">${inline('A1', 'SKU')}${inline('B1', 'Title')}</row>'
        '<row r="2">${inline('A2', 'BF-1')}${inline('B2', 'Tee')}</row></sheetData>'
        '${filler(XlsxReader.maxPartBytes)}</worksheet>';
      var data = deflate(sheet);
      var parts = workbookParts({'Products': ''})..remove('xl/worksheets/sheet1.xml');

      // The zip headers claim 1000 bytes; the part inflates to over 40 MB.
      var understated = zipParts(parts, deflated: {'xl/worksheets/sheet1.xml': (data, 1000)});
      expect(ZipDecoder().decodeBytes(understated).findFile('xl/worksheets/sheet1.xml')!.size, 1000);
      expect(await readError('bomb.xlsx', understated), XlsxReader.tooLarge);

      // Honest headers are refused before anything is inflated.
      var honest = zipParts(parts, deflated: {'xl/worksheets/sheet1.xml': (data, sheet.length)});
      expect(await readError('big.xlsx', honest), XlsxReader.tooLarge);
    });

    test('the excel package fallback only gets files whose parts all inflate within the limits', () async {
      // The Products sheet is empty, so the excel package gets a second try,
      // and it inflates every part, including the Notes sheet the reader
      // never opens.
      var notes = '<worksheet xmlns="$mainNs"><sheetData/>${filler(XlsxReader.maxPartBytes)}</worksheet>';
      var parts = workbookParts({'Products': '', 'Notes': ''})..remove('xl/worksheets/sheet2.xml');
      var bytes = zipParts(parts, deflated: {'xl/worksheets/sheet2.xml': (deflate(notes), 1000)});

      expect(await readError('notes.xlsx', bytes), XlsxReader.tooLarge);
      expect(() => readXlsxWithExcelPackage(bytes), throwsA(isA<SpreadsheetReadException>()));
    });

    test('all parts together are limited too', () async {
      // Each part is under the part limit; the headers understate them all.
      var text = filler(XlsxReader.maxTotalBytes ~/ 3);
      var data = deflate(text);
      Uint8List parts(int count) => zipParts(const {}, deflated: {
        for (var i = 1; i <= count; i++) 'part$i.xml': (data, 1000),
      });

      expect(text.length, lessThan(XlsxReader.maxPartBytes));
      expect(() => XlsxReader.checkSizes(parts(2)), returnsNormally);
      expect(() => XlsxReader.checkSizes(parts(3)), throwsA(isA<SpreadsheetReadException>()));
    });
  });

  group('wide files', () {
    test('a value far to the right of the products is reported with its row and column', () async {
      // Column 1202 (ATF).
      var csv = 'SKU,Title\nBF-1,Tee${',' * 1200}x\n';
      expect(await readError('wide.csv', Uint8List.fromList(utf8.encode(csv))),
        'Row 2 has a value in column ATF, too far to the right. Delete it and upload the file again.');
    });
  });
}
