import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';

/// A made-up ERP item export with the column layout of a real client export
/// (sheet "Report", a title in row 2, the header in row 3, one row per size
/// and color, two columns without a name that hold "entry" markers). Every
/// value is invented. test/fixtures/import/erp_report.xlsx has exactly
/// these cells (tool/import_fixtures/gen_erp_fixture.dart writes it).
class ErpSamples {
  static const fileName = 'item-master.xlsx';
  static const sheetName = 'Report';
  static const title = 'ITEM MASTER WEBSITE';

  static const headers = [
    'SNO.', 'SYSTEM ITEM CODE', 'ITEM CODE', 'BRAND NAME', 'LEVEL1', 'LEVEL2', 'LEVEL3', 'ITEM NAME',
    'ITEM NAME W/O SHADE', 'SHADE NAME', 'PACK NAME', 'MRP', 'ITEM DESCRIPTION', 'CREATION DATE', '', '',
  ];

  /// Data rows by row number (4 to 18): SYSTEM ITEM CODE .. CREATION DATE,
  /// then columns O and P. SNO. is added by [rows].
  static const data = <int, List<String>>{
    4: ['9001', 'ZX0001', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 BLUE 01', 'DEMO KURTA 101', 'BLUE', '01', '499', '', '01/02/2025', '', ''],
    5: ['9002', 'ZX0002', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 BLUE 02', 'DEMO KURTA 101', 'BLUE', '02', '549', '', '01/02/2025', '', ''],
    6: ['9003', 'ZX0003', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 MAROON 01', 'DEMO KURTA 101', 'MAROON', '01', '499', '', '01/02/2025', '', ''],
    7: ['9004', 'ZX0004', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PEACH 4', 'DEMO FROCK 22', 'PEACH', '4', '650', 'Soft cotton frock', '03/02/2025', '', ''],
    8: ['9005', 'ZX0005', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PEACH 5', 'DEMO FROCK 22', 'PEACH', '5', '650', 'Soft cotton frock', '03/02/2025', '', ''],
    9: ['9006', 'ZX0006', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PINK/R BLUE 4', 'DEMO FROCK 22', 'PINK/R BLUE', '4', '650', 'Soft cotton frock', '03/02/2025', '', ''],
    10: ['9007', 'ZX0007', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH ORG 36', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'ORANGE', '36', '320', '', '05/02/2025', '', ''],
    11: ['9008', 'ZX0008', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH ORG 38', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'ORANGE', '38', '340', '', '05/02/2025', '', ''],
    12: ['9009', 'ZX0009', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH GRN 36', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'GREEN PRINT', '36', '320', '', '05/02/2025', '', ''],
    13: ['9010', 'ZX0010', 'DEMO BRAND', 'UNISEX', 'SOCKS', 'NA', 'DEMO SOCKS 3 PACK ASSORTED FREE', 'DEMO SOCKS 3 PACK', 'ASSORTED', 'FREE', '199', '', '07/02/2025', '', 'entry'],
    14: ['9011', 'ZX0011', 'DEMO BRAND', 'MENS', 'T SHIRTS', '(NIL)', 'DEMO TEE 7 NAVY BLUE M', 'DEMO TEE 7', 'NAVY BLUE', 'M', '399', '', '07/02/2025', '', ''],
    15: ['9012', 'ZX0012', 'DEMO BRAND', 'MENS', 'T SHIRTS', '(NIL)', 'DEMO TEE 7 NAVY BLUE L', 'DEMO TEE 7', 'NAVY BLUE', 'L', '399', '', '07/02/2025', 'entry', ''],
    16: ['9013', 'ZX0013', 'DEMO BRAND', 'LADIES', 'NIGHT SUIT', '(NIL)', 'DEMO NIGHT SUIT 5 WINE XL', 'DEMO NIGHT SUIT 5', 'WINE', 'XL', '899', '', '09/02/2025', '', 'entry'],
    17: ['9014', 'ZX0014', 'DEMO BRAND', 'KIDS', 'BABA SUIT', '(NIL)', 'DEMO BABA SUIT 9 CREAM 00', 'DEMO BABA SUIT 9', 'CREAM', '00', '450', '', '09/02/2025', '', 'entry'],
    18: ['9015', 'ZX0015', '(NIL)', '(NIL)', '(NIL)', '(NIL)', 'DEMO TEST ITEM BLACK 42x42', 'DEMO TEST ITEM', 'BLACK', '42x42', '1', '', '11/02/2025', '', ''],
  };

  static List<SpreadsheetRow> get rows => [
    for (var entry in data.entries)
      SpreadsheetRow(rowNumber: entry.key, cells: ['${entry.key - 3}', ...entry.value]),
  ];

  /// The export as the reader returns it (row 2's merged title above the
  /// header).
  static SpreadsheetTable get table => SpreadsheetTable(
    sheetName: sheetName,
    headerRowNumber: 3,
    headers: headers,
    rows: rows,
    leadingRows: [SpreadsheetRow(rowNumber: 2, cells: [for (var i = 0; i < 14; i++) title, '', ''])],
  );

  static final categories = [
    CategoryEntity(categoryId: 'frocks', title: 'Frocks', image: ''),
    CategoryEntity(categoryId: 'school-uniform', title: 'School', image: ''),
    CategoryEntity(categoryId: 'misc', title: 'Misc', image: ''),
  ];

  /// What an admin chooses for this export: products grouped by ITEM NAME
  /// W/O SHADE, UNIFORM worn by kids, other values matched by name, the
  /// test item's empty gender and category filled in.
  static ProductImportMapping get mapping => const ProductImportMapping(
    headerRow: 3,
    headers: headers,
    fields: {
      ProductImportField.title: ImportFieldSource(column: 'ITEM NAME W/O SHADE'),
      ProductImportField.category: ImportFieldSource(column: 'LEVEL2', value: 'misc'),
      ProductImportField.gender: ImportFieldSource(column: 'LEVEL1', value: '3'),
      ProductImportField.price: ImportFieldSource(column: 'MRP'),
      ProductImportField.sizes: ImportFieldSource(column: 'PACK NAME'),
      ProductImportField.colors: ImportFieldSource(column: 'SHADE NAME'),
      ProductImportField.description: ImportFieldSource(column: 'ITEM DESCRIPTION'),
      ProductImportField.sku: ImportFieldSource(column: 'ITEM CODE'),
    },
    groupBy: 'ITEM NAME W/O SHADE',
    genderValues: {'uniform': 6},
    categoryValues: {
      'kurta sets': '+new:Kurta Sets',
      'frocks': 'frocks',
      'school': 'school-uniform',
      'socks': '+new:Socks',
      't shirts': '+new:T Shirts',
      'night suit': '+new:Night Suit',
      'baba suit': '+new:Baba Suit',
    },
  );
}
