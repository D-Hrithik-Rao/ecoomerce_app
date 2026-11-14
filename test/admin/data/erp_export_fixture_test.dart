import 'dart:io';
import 'dart:typed_data';

import 'package:babli_fashion/data/admin/bulk/excel_product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapper.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/erp_samples.dart';

/// test/fixtures/import/erp_report.xlsx: a made-up ERP export with the
/// layout of a real client export (tool/import_fixtures/gen_erp_fixture.dart).
void main() {
  late SpreadsheetTable table;

  setUpAll(() {
    var bytes = File('test/fixtures/import/erp_report.xlsx').readAsBytesSync();
    var read = readProductSpreadsheet(SpreadsheetFile(fileName: 'erp_report.xlsx', bytes: Uint8List.fromList(bytes)));
    table = read.fold((error) => fail(error), (value) => value);
  });

  test('reads the Report sheet with the header found in row 3, below the merged title', () {
    expect(table.sheetName, 'Report');
    expect(table.headerRowNumber, 3);
    expect(table.headers, ErpSamples.headers);
    expect(table.leadingRows.single.rowNumber, 2);
    expect(table.leadingRows.single.cells, ErpSamples.table.leadingRows.single.cells);
    expect(ProductImportColumns.matchesTemplate(table.headers), isFalse);
  });

  test('every data row as ErpSamples has it: placeholders kept, a blank description empty, O and P unnamed', () {
    expect(table.rows.map((row) => row.rowNumber), ErpSamples.data.keys);
    for (var i = 0; i < table.rows.length; i++) {
      expect(table.rows[i].cells, ErpSamples.rows[i].cells, reason: 'row ${table.rows[i].rowNumber}');
    }
    // MRP is a number cell; it reads as written.
    expect(table.rows.first.cells[11], '499');
    expect(table.rows.first.cells[10], '01');
  });

  test('the same export saved as CSV reads the same way', () {
    var csv = StringBuffer('${ErpSamples.title}\n');
    String quote(String cell) => cell.contains(',') ? '"$cell"' : cell;
    csv.writeln(ErpSamples.headers.map(quote).join(','));
    for (var row in ErpSamples.rows) {
      csv.writeln(row.cells.map(quote).join(','));
    }
    var read = readProductSpreadsheet(SpreadsheetFile(
      fileName: 'item-master.csv',
      bytes: Uint8List.fromList(csv.toString().codeUnits),
    ));
    var fromCsv = read.fold((error) => fail(error), (value) => value);
    expect(fromCsv.headerRowNumber, 2);
    expect(fromCsv.leadingRows.single.cells.first, ErpSamples.title);
    expect(fromCsv.headers.take(14), ErpSamples.headers.take(14));
    expect(fromCsv.rows, hasLength(15));
    expect(fromCsv.rows.last.cells[10], '42x42');
  });

  test('the suggested matching (plus the one value it can not know) plans 8 products from 15 rows', () {
    var mapping = ProductImportSuggestions.suggest(table, ErpSamples.categories);
    expect(ProductImportMapper.problems(table, mapping, ErpSamples.categories),
      ['Choose a gender for UNIFORM, or a gender for every other value.']);
    var plan = ProductImportMapper.plan(
      table: table,
      fileName: 'erp_report.xlsx',
      mapping: mapping.withGenderValue('uniform', 6),
      context: ProductImportContext(categories: ErpSamples.categories, products: const []),
      updateExisting: true,
      newProductId: () => 'id',
    );
    expect(plan.sourceRowCount, 15);
    expect(plan.rows, hasLength(8));
    expect(plan.priceVariesCount, 2);
    // The test item has no gender or category in the file.
    expect(plan.invalidCount, 1);
    expect(plan.rows.last.sku, 'DEMO-TEST-ITEM');
  });
}
