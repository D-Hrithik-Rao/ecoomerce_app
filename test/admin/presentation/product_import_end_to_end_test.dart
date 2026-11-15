import 'dart:convert';
import 'dart:typed_data';

import 'package:babli_fashion/data/admin/bulk/excel_product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_import.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart' show Right;
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

/// Records what reaches the repository; new products get the ids new-1,
/// new-2, ... Categories and products are [SampleData]'s.
class _RecordingRepository extends FakeAdminProductRepository {
  var _ids = 0;

  @override
  String newProductId() => 'new-${++_ids}';
}

/// Tall enough to build every preview row; still phone width.
const _tallPhone = Size(360, 2400);

/// The cells of [row] (1-based, as Excel shows it) from column A.
void _putRow(Sheet sheet, int row, List<CellValue ?> values) {
  // The rows below list the columns without Subcategory (column D), which
  // stays empty.
  var cells = values.length > 3 ? [...values.take(3), null, ...values.skip(3)] : values;
  for (var column = 0; column < cells.length; column++) {
    var value = cells[column];
    if (value != null) {
      sheet.updateCell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row - 1), value);
    }
  }
}

/// The template filled in the way an admin would, saved by another xlsx
/// writer (the `excel` package): an ignored "Supplier" column, an empty row,
/// and every kind of row against [SampleData].
Uint8List _fillTemplate(Uint8List template) {
  TextCellValue text(String value) => TextCellValue(value);
  var excel = Excel.decodeBytes(template);
  var sheet = excel['Products'];
  // Columns: SKU, Title, Category, (Subcategory,) Gender, Price, Discounted price, Stock,
  // Sizes, Colors, Image URLs, Description, Hidden, then "Supplier".
  _putRow(sheet, 1, [for (var i = 0; i < 12; i++) null, text('Supplier')]);
  // New: lower-case SKU with a trailing space, double space in the title,
  // category in capitals, "Men's", numbers as number cells, a color with a
  // hex code, two image links on separate lines, FALSE as a boolean cell.
  _putRow(sheet, 2, [
    text('bf-polo-010 '), text('Pique  Polo Shirt'), text('MEN'), text("Men's"), const IntCellValue(1299),
    const DoubleCellValue(999.5), const IntCellValue(18), text('S, M, L, XL'), text('Navy, white, Mint #98FF98'),
    text('https://cdn.example.com/polo-front.jpg\nhttps://cdn.example.com/polo-back.jpg'),
    text('Breathable cotton pique.'), const BoolCellValue(false), text('Acme Textiles'),
  ]);
  // New and hidden: category by id, "F", a price typed as text with the
  // rupee sign, only a hex code as color, no stock (not tracked).
  _putRow(sheet, 3, [
    text('BF-SCARF-011'), text('Silk Scarf'), text('women'), text('F'), text('₹1,499'), null, null,
    text('One size'), text('#B91C1C'), text('https://cdn.example.com/scarf.jpg'), null, text('Yes'),
  ]);
  // Row 4 is left empty.
  // Update of "Classic T-Shirt" (BF-TSHIRT-001): only price and stock.
  _putRow(sheet, 5, [
    text('bf-tshirt-001'), null, null, null, const IntCellValue(899), null, const IntCellValue(30),
  ]);
  // "Denim Jacket" with its current title and price: no changes.
  _putRow(sheet, 6, [text('BF-JACKET-002'), text('Denim Jacket'), null, null, const IntCellValue(3499)]);
  // Errors: an unknown category and no price for a new product.
  _putRow(sheet, 7, [
    text('BF-BAG-012'), text('Canvas Tote'), text('Accessories'), text('Women'), null, null, null,
    text('One size'), text('Beige'), text('https://cdn.example.com/tote.jpg'),
  ]);
  // Error: an http:// image link.
  _putRow(sheet, 8, [
    text('BF-CAP-013'), text('Cotton Cap'), text('Men'), text('Men'), const IntCellValue(499), null,
    const IntCellValue(40), text('Free size'), text('Black'), text('http://cdn.example.com/cap.jpg'),
  ]);
  // New, with a warning: "Knit Sweater" exists without an SKU.
  _putRow(sheet, 9, [
    text('BF-KNIT-004'), text('Knit Sweater'), text('Women'), text('Women'), const IntCellValue(2799), null,
    const IntCellValue(9), text('S, M'), text('Beige'), text('https://cdn.example.com/knit.jpg'),
  ]);
  return Uint8List.fromList(excel.encode()!);
}

List<String> _colors(ProductDraft draft) => [for (var color in draft.colors) '${color.title} ${color.rgb.join(',')}'];

void main() {
  setUpScreenTests();

  late _RecordingRepository repository;
  late FakeSpreadsheetFiles files;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = _RecordingRepository();
    sl.registerSingleton<AdminProductRepository>(repository);
    files = FakeSpreadsheetFiles();
  });

  Future<PageHost> openImport(WidgetTester tester) {
    return pumpPushedPage(tester, () => AdminProductImportPage(files: files), size: _tallPhone);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    var target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(target);
    await settle(tester);
  }

  Finder chip(String label) => find.widgetWithText(ChoiceChip, label);

  String stat(WidgetTester tester, String label) =>
    tester.widget<StatCard>(find.widgetWithText(StatCard, label)).value;

  test('the real codec, planner and use cases are the ones in use', () async {
    await setUpFakeDependencies(admin: true);
    expect(sl<ProductSpreadsheetCodec>(), isA<ExcelProductSpreadsheetCodec>());
    expect(sl<ReadProductSpreadsheetUseCase>().runtimeType, ReadProductSpreadsheetUseCase);
    expect(sl<LoadProductImportContextUseCase>().runtimeType, LoadProductImportContextUseCase);
    expect(sl<PlanProductImportUseCase>().runtimeType, PlanProductImportUseCase);
    expect(sl<ImportProductsUseCase>().runtimeType, ImportProductsUseCase);
  });

  testWidgets('template -> filled-in .xlsx -> preview -> import -> result', (tester) async {
    var host = await openImport(tester);

    // 1. The template, built by the real codec.
    await tapText(tester, 'Download template');
    expect(files.saves.single.$1, ProductSpreadsheetCodec.templateFileName);
    expect(find.textContaining('Template saved.'), findsOneWidget);

    // 2. Filled in and chosen.
    var filled = _fillTemplate(files.saves.single.$2);
    files.pick = Right(SpreadsheetFile(fileName: 'october-stock.xlsx', bytes: filled));
    await tapText(tester, 'Choose file');

    // 3. The preview.
    expect(find.text('october-stock.xlsx'), findsOneWidget);
    expect(find.text('Sheet "Products" · 7 rows'), findsOneWidget);
    expect(find.text('The column "Supplier" is not used and was ignored.'), findsOneWidget);
    expect(find.text("1 of your products has no SKU yet, so rows in this file can't update it. The 3 new rows "
      'will be added as new products. To update that product instead, add its SKU in the product editor '
      'first, then choose the file again.'), findsOneWidget);
    expect(find.text('1 row may duplicate a product you already have. It can still be imported, so check that '
      'it is right.'), findsOneWidget);
    expect(chip('All (7)'), findsOneWidget);
    expect(chip('New (3)'), findsOneWidget);
    expect(chip('Updates (1)'), findsOneWidget);
    expect(chip('No changes (1)'), findsOneWidget);
    expect(chip('Errors (2)'), findsOneWidget);
    expect(find.text('Row 2 · BF-POLO-010 · Pique Polo Shirt'), findsOneWidget);
    expect(find.text('Row 5 · BF-TSHIRT-001 · Classic T-Shirt'), findsOneWidget);
    expect(find.text('Changes: Price, Stock'), findsOneWidget);
    expect(find.text('Row 6 · BF-JACKET-002 · Denim Jacket'), findsOneWidget);
    expect(find.text('Category "Accessories" not found. Use one of: Men, Women, Shoes, Bags.'), findsOneWidget);
    expect(find.text('Fill in Price: it is required for a new product.'), findsOneWidget);
    expect(find.text('Image link "http://cdn.example.com/cap.jpg" starts with http://. Use its https:// address: '
      'phones only show images from secure links.'), findsOneWidget);
    expect(find.text('A product named "Knit Sweater" already exists without an SKU. If this row is the same '
      'product, add the SKU to it in the product editor instead, so it is not created twice.'), findsOneWidget);
    expect(find.text('2 rows with errors will be skipped.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 4. Import.
    await tapText(tester, 'Import 4 products');
    expect(find.text('3 new products will be created and 1 existing product will be updated. 1 new product may '
      'duplicate a product you already have. 2 rows with errors will be skipped.\n\nKeep this screen open until '
      'the import finishes.'), findsOneWidget);
    await tapText(tester, 'Import');

    // 5. The result: the rows with errors are listed, so the admin knows what to fix.
    expect(find.text('Import finished: 2 rows skipped'), findsOneWidget);
    expect(stat(tester, 'Created'), '3');
    expect(stat(tester, 'Updated'), '1');
    expect(stat(tester, 'Failed'), '0');
    expect(find.text('Not imported: 2 rows with errors and 1 row with no changes.'), findsOneWidget);
    expect(find.text('Rows that were skipped'), findsOneWidget);
    expect(find.text('Row 7 · BF-BAG-012 · Canvas Tote'), findsOneWidget);
    expect(find.text('Row 8 · BF-CAP-013 · Cotton Cap'), findsOneWidget);

    // What reached the repository: the importable rows, in file order.
    var rows = repository.importedRows.single;
    expect(rows.map((row) => row.rowNumber), [2, 3, 5, 9]);
    expect(rows.map((row) => row.action), [
      ProductImportAction.create,
      ProductImportAction.create,
      ProductImportAction.update,
      ProductImportAction.create,
    ]);

    var polo = rows[0].draft!;
    expect(polo.isNew, isTrue);
    expect(polo.sku, 'BF-POLO-010');
    expect(polo.title, 'Pique Polo Shirt');
    expect(polo.categoryId, 'men');
    expect(polo.gender, 1);
    expect(polo.price, 1299);
    expect(polo.discountedPrice, 999.5);
    expect(polo.stock, 18);
    expect(polo.sizes, ['S', 'M', 'L', 'XL']);
    expect(_colors(polo), ['Navy 30,58,138', 'White 255,255,255', 'Mint 152,255,152']);
    expect(polo.images, ['https://cdn.example.com/polo-front.jpg', 'https://cdn.example.com/polo-back.jpg']);
    expect(polo.description, 'Breathable cotton pique.');
    expect(polo.archived, isFalse);
    expect(polo.salesNumber, 0);

    var scarf = rows[1].draft!;
    expect(scarf.isNew, isTrue);
    expect(scarf.sku, 'BF-SCARF-011');
    expect(scarf.title, 'Silk Scarf');
    expect(scarf.categoryId, 'women');
    expect(scarf.gender, 2);
    expect(scarf.price, 1499);
    expect(scarf.discountedPrice, 0);
    expect(scarf.stock, isNull);
    expect(scarf.sizes, ['One size']);
    expect(_colors(scarf), ['#B91C1C 185,28,28']);
    expect(scarf.images, ['https://cdn.example.com/scarf.jpg']);
    expect(scarf.description, '');
    expect(scarf.archived, isTrue);

    // The update keeps every value the row left empty.
    var tshirt = SampleData.products.first;
    var update = rows[2].draft!;
    expect(rows[2].existing, same(tshirt));
    expect(rows[2].changes, [ProductImportField.price, ProductImportField.stock]);
    expect(update.isNew, isFalse);
    expect(update.productId, 'p1');
    expect(update.sku, 'BF-TSHIRT-001');
    expect(update.title, tshirt.title);
    expect(update.categoryId, 'men');
    expect(update.gender, 1);
    expect(update.price, 899);
    expect(update.discountedPrice, 699);
    expect(update.stock, 30);
    expect(update.sizes, tshirt.sizes);
    expect(_colors(update), ['Black 0,0,0', 'White 255,255,255', 'Blue 33,97,190']);
    expect(update.images, tshirt.images);
    expect(update.description, tshirt.description);
    expect(update.archived, isFalse);
    expect(update.salesNumber, 45);

    var knit = rows[3].draft!;
    expect(knit.sku, 'BF-KNIT-004');
    expect(knit.title, 'Knit Sweater');
    expect(knit.categoryId, 'women');
    expect(knit.gender, 2);
    expect(knit.price, 2799);
    expect(knit.stock, 9);
    expect(knit.sizes, ['S', 'M']);
    expect(_colors(knit), ['Beige 222,203,164']);
    expect(knit.images, ['https://cdn.example.com/knit.jpg']);
    expect(knit.archived, isFalse);
    expect(rows[3].warnings.single.field, ProductImportField.title);

    // New products got their own ids from the repository.
    var newIds = [for (var row in rows) if (row.action == ProductImportAction.create) row.draft!.productId];
    expect(newIds.toSet(), hasLength(3));
    expect(newIds, everyElement(startsWith('new-')));

    await tapText(tester, 'Done');
    expect(host.popped, isTrue);
    expect(host.result, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a CSV file goes through the same preview and import', (tester) async {
    var csv = '﻿SKU;Title;Category;Gender;Price;Sizes;Colors;Image URLs;Stock\r\n'
      'bf-linen-020;Linen Shirt;Men;M;"1,599";M, L;White;https://cdn.example.com/linen.jpg;12\r\n'
      'BF-SNEAKER-005;;;;4499;;;;\r\n';
    files.pick = Right(SpreadsheetFile(fileName: 'linen.csv', bytes: Uint8List.fromList(utf8.encode(csv))));
    var host = await openImport(tester);
    await tapText(tester, 'Choose file');

    expect(find.text('linen.csv'), findsOneWidget);
    // CSV files have no sheets.
    expect(find.text('2 rows'), findsOneWidget);
    expect(chip('New (1)'), findsOneWidget);
    expect(chip('Updates (1)'), findsOneWidget);
    expect(chip('Errors (0)'), findsOneWidget);
    expect(find.text('Changes: Price'), findsOneWidget);

    await tapText(tester, 'Import 2 products');
    await tapText(tester, 'Import');
    expect(find.text('Import finished'), findsOneWidget);
    expect(stat(tester, 'Created'), '1');
    expect(stat(tester, 'Updated'), '1');

    var rows = repository.importedRows.single;
    var linen = rows[0].draft!;
    expect(linen.sku, 'BF-LINEN-020');
    expect(linen.categoryId, 'men');
    expect(linen.gender, 1);
    expect(linen.price, 1599);
    expect(linen.discountedPrice, 0);
    expect(linen.stock, 12);
    expect(linen.sizes, ['M', 'L']);
    expect(_colors(linen), ['White 255,255,255']);
    expect(linen.images, ['https://cdn.example.com/linen.jpg']);
    expect(linen.archived, isFalse);

    var sneaker = rows[1].draft!;
    expect(sneaker.productId, 'p5');
    expect(sneaker.price, 4499);
    expect(sneaker.discountedPrice, 3299);
    expect(sneaker.stock, 12);
    expect(rows[1].changes, [ProductImportField.price]);

    await tapText(tester, 'Done');
    expect(host.result, isTrue);
  });
}
