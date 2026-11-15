import 'dart:async';
import 'dart:typed_data';

import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_catalog_sync.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_import.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

/// Tall enough to build every preview row; still phone width.
const _tallPhone = Size(360, 2200);

const _sampleSkipped = 'Import finished: 2 rows skipped';

void main() {
  setUpScreenTests();

  late FakeImport fakes;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    fakes = setUpFakeImport();
  });

  Future<PageHost> openImport(WidgetTester tester, {Size size = _tallPhone}) {
    return pumpPushedPage(tester, () => AdminProductImportPage(files: fakes.files), size: size);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    var target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(target);
    await settle(tester);
  }

  Finder chip(String label) => find.widgetWithText(ChoiceChip, label);

  Future<void> tapChip(WidgetTester tester, String label) async {
    await tester.tap(chip(label));
    await settle(tester);
  }

  String stat(WidgetTester tester, String label) =>
    tester.widget<StatCard>(find.widgetWithText(StatCard, label)).value;

  double buttonHeight(WidgetTester tester, String label) => tester.getSize(
    find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>())).height;

  Future<void> importAll(WidgetTester tester) async {
    await tapText(tester, 'Import 4 products');
    expect(find.text('Import products?'), findsOneWidget);
    await tapText(tester, 'Import');
  }

  group('start screen', () {
    testWidgets('explains the steps and lists every column', (tester) async {
      await openImport(tester, size: const Size(360, 780));

      expect(find.text('Bulk upload'), findsOneWidget);
      expect(find.text('Add or update many products at once'), findsOneWidget);
      expect(find.text('Download template'), findsOneWidget);
      expect(find.text('Choose file'), findsOneWidget);

      // Collapsed on phones.
      expect(find.text('Image URLs'), findsNothing);
      await tapText(tester, 'Columns');
      for (var column in ProductImportColumns.all) {
        expect(find.text(column.header), findsOneWidget);
        expect(find.text(column.help), findsOneWidget);
      }
      expect(find.text('Required'), findsNWidgets(ProductImportColumns.requiredColumns.length));
      expect(find.text('Optional'), findsNWidgets(
        ProductImportColumns.all.length - ProductImportColumns.requiredColumns.length));
      expect(tester.takeException(), isNull);
    });

    testWidgets('downloads the template', (tester) async {
      await openImport(tester);
      await tapText(tester, 'Download template');

      expect(fakes.files.saves, hasLength(1));
      expect(fakes.files.saves.single.$1, ProductSpreadsheetCodec.templateFileName);
      expect(fakes.files.saves.single.$2, fakes.codec.template);
      // The template lists the store's categories.
      expect(fakes.codec.templates.single.map((c) => c.title), SampleData.categories.map((c) => c.title));
      expect(find.textContaining('Template saved.'), findsOneWidget);
    });

    testWidgets('a cancelled template save shows no message', (tester) async {
      fakes.files.saveResult = const Right(false);
      await openImport(tester);
      await tapText(tester, 'Download template');

      expect(fakes.files.saves, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Download template'), findsOneWidget);
    });

    testWidgets('a cancelled file choice keeps the start screen without a message', (tester) async {
      fakes.files.pick = null;
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(fakes.files.picks, 1);
      expect(fakes.codec.reads, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Choose file'), findsOneWidget);
    });

    testWidgets('a picker failure is explained', (tester) async {
      const message = 'The app is not allowed to open your files. Allow file access in the device settings, then try again.';
      fakes.files.pick = const Left(message);
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(find.text(message), findsOneWidget);
      expect(find.text('Choose file'), findsOneWidget);
    });

    testWidgets('a chosen file that takes a while to open shows that it is opening', (tester) async {
      fakes.files.opening = Completer<void>();
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(find.text('Opening the file…'), findsOneWidget);
      expect(find.text('A file stored in Google Drive or another cloud app can take a moment to download.'),
        findsOneWidget);
      expect(find.text('Choose file'), findsNothing);
      expect(fakes.codec.reads, isEmpty);

      fakes.files.opening!.complete();
      await settle(tester);
      expect(chip('New (3)'), findsOneWidget);
      expect(fakes.files.picks, 1);
    });

    testWidgets('a chosen file that cannot be opened brings back the start screen with the reason', (tester) async {
      const message = 'Could not open the selected file. If it is in Google Drive or another cloud app, '
        'download it to your phone first, then try again.';
      fakes.files.opening = Completer<void>();
      fakes.files.pick = const Left(message);
      await openImport(tester);
      await tapText(tester, 'Choose file');
      expect(find.text('Opening the file…'), findsOneWidget);

      fakes.files.opening!.complete();
      await settle(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.text('Choose file'), findsOneWidget);
      expect(find.text('Opening the file…'), findsNothing);
    });

    testWidgets('the buttons are at least 48 dp tall next to the column list', (tester) async {
      await openImport(tester, size: const Size(700, 900));
      for (var label in ['Download template', 'Choose file']) {
        expect(buttonHeight(tester, label), greaterThanOrEqualTo(48));
      }
    });
  });

  group('preview and import', () {
    testWidgets('choose a file, review it, switch updates off and on, import', (tester) async {
      var host = await openImport(tester);
      var revision = AdminCatalogSync.products.value;
      await tapText(tester, 'Choose file');

      expect(fakes.codec.reads.single.fileName, ImportSamples.fileName);
      expect(fakes.planner.calls.single.updateExisting, isTrue);
      expect(fakes.planner.calls.single.context.products, hasLength(SampleData.products.length));
      expect(find.text(ImportSamples.fileName), findsOneWidget);
      expect(find.text('Sheet "Products" · 7 rows'), findsOneWidget);
      expect(find.text('The column "Supplier" is not used and was ignored.'), findsOneWidget);
      // "Knit Sweater" has no SKU, so no row can update it.
      expect(find.text("1 of your products has no SKU yet, so rows in this file can't update it. The 3 new "
        'rows will be added as new products. To update that product instead, add its SKU in the product '
        'editor first, then choose the file again.'), findsOneWidget);
      expect(find.text('2 rows have warnings, and 1 of them may duplicate a product you already have. '
        'They can still be imported, so check that they are right.'), findsOneWidget);
      expect(chip('All (7)'), findsOneWidget);
      expect(chip('New (3)'), findsOneWidget);
      expect(chip('Updates (1)'), findsOneWidget);
      expect(chip('No changes (1)'), findsOneWidget);
      expect(chip('Errors (2)'), findsOneWidget);
      expect(find.text('Row 3 · BF-TSHIRT-001 · Classic T-Shirt'), findsOneWidget);
      expect(find.text('Changes: Price, Stock'), findsOneWidget);
      expect(find.text('Row 6 · No SKU · Linen Shirt'), findsOneWidget);
      // The planner's messages name their column, so they are shown as written.
      expect(find.text('Enter an SKU. Every product needs its own code, e.g. BF-TSHIRT-001.'), findsOneWidget);
      expect(find.text('Image link "https://drive.google.com/file/d/1AbCdEf/view" opens a sharing page, not the '
        'image itself, so the photo may not show. Use a direct image link (it usually ends in .jpg, .png or '
        '.webp), or add the photo in the product editor.'), findsOneWidget);
      expect(find.textContaining('A product named "Knit Sweater" already exists without an SKU.'), findsOneWidget);
      expect(find.text('2 rows with errors will be skipped.'), findsOneWidget);
      expect(find.text('Import 4 products'), findsOneWidget);

      // The chips filter the rows; tapping the selected chip shows all again.
      await tapChip(tester, 'Errors (2)');
      expect(find.text('Row 5 · BF-SCARF-011 · Silk Scarf'), findsOneWidget);
      expect(find.text('Category "Accessories" not found. Use one of: Men, Women, Shoes, Bags.'), findsOneWidget);
      expect(find.text('Fill in Price: it is required for a new product.'), findsOneWidget);
      expect(find.text('Row 2 · BF-POLO-010 · Pique Polo Shirt'), findsNothing);
      await tapChip(tester, 'Errors (2)');
      expect(find.text('Row 2 · BF-POLO-010 · Pique Polo Shirt'), findsOneWidget);

      // Switching updates off re-plans from the rows already read.
      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      expect(fakes.planner.calls.last.updateExisting, isFalse);
      expect(fakes.codec.reads, hasLength(1));
      expect(chip('Updates (0)'), findsOneWidget);
      expect(chip('Errors (4)'), findsOneWidget);
      expect(find.text('Import 3 products'), findsOneWidget);
      expect(find.text('4 rows with errors will be skipped.'), findsOneWidget);

      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      expect(fakes.planner.calls.last.updateExisting, isTrue);
      expect(find.text('Import 4 products'), findsOneWidget);

      await tapText(tester, 'Import 4 products');
      expect(find.textContaining('3 new products will be created and 1 existing product will be updated. '
        '1 new product may duplicate a product you already have. 2 rows with errors will be skipped.'),
        findsOneWidget);
      await tapText(tester, 'Import');

      expect(fakes.repository.importedRows.single.map((row) => row.rowNumber), [2, 3, 7, 8]);
      // Rows with errors were skipped, so this is not reported as a success.
      expect(find.text(_sampleSkipped), findsOneWidget);
      expect(find.text('Your catalog is up to date.'), findsNothing);
      expect(find.byIcon(Icons.priority_high_rounded), findsOneWidget);
      expect(find.text('2 rows had errors and were not imported. Fix them in the file and upload it again: '
        'products that were saved show as "No changes", so nothing is added twice.'), findsOneWidget);
      expect(stat(tester, 'Created'), '3');
      expect(stat(tester, 'Updated'), '1');
      expect(stat(tester, 'Failed'), '0');
      expect(find.text('Not imported: 2 rows with errors and 1 row with no changes.'), findsOneWidget);
      // The skipped rows, with the first error of each.
      expect(find.text('Rows that were not saved'), findsNothing);
      expect(find.text('Rows that were skipped'), findsOneWidget);
      expect(find.text('Row 5 · BF-SCARF-011 · Silk Scarf'), findsOneWidget);
      expect(find.text('Category "Accessories" not found. Use one of: Men, Women, Shoes, Bags.'), findsOneWidget);
      expect(find.text('Fill in Price: it is required for a new product.'), findsNothing);
      expect(find.text('Row 6 · No SKU · Linen Shirt'), findsOneWidget);
      expect(find.text('Enter an SKU. Every product needs its own code, e.g. BF-TSHIRT-001.'), findsOneWidget);
      // Product lists refresh the way they do after the editor saves.
      expect(AdminCatalogSync.products.value, revision + 1);

      await tapText(tester, 'Done');
      expect(host.popped, isTrue);
      expect(host.result, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows open their details', (tester) async {
      await openImport(tester);
      await tapText(tester, 'Choose file');

      await tapText(tester, 'Row 2 · BF-POLO-010 · Pique Polo Shirt');
      expect(find.text('Row 2 · SKU BF-POLO-010'), findsOneWidget);
      expect(find.text('₹999.00'), findsOneWidget);
      expect(find.text('₹1,299.00'), findsOneWidget);
      expect(find.text('18 in stock'), findsOneWidget);
      expect(find.text('Men'), findsOneWidget);
      expect(find.text('XL'), findsOneWidget);
      expect(find.text('Navy'), findsOneWidget);
      expect(find.text('White'), findsOneWidget);
      expect(find.text('Breathable cotton pique polo.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tapAt(const Offset(180, 40));
      await settle(tester);

      // An update shows what changes.
      await tapText(tester, 'Row 3 · BF-TSHIRT-001 · Classic T-Shirt');
      expect(find.text('Price: ₹899.00, was ₹999.00'), findsOneWidget);
      expect(find.text('Stock: 30, was 24'), findsOneWidget);
      await tester.tapAt(const Offset(180, 40));
      await settle(tester);

      // A row with errors shows what the file contains.
      await tapText(tester, 'Row 5 · BF-SCARF-011 · Silk Scarf');
      expect(find.text('In the file'), findsOneWidget);
      expect(find.text('Accessories'), findsOneWidget);
      expect(find.text('Category *'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a file with file errors cannot be imported', (tester) async {
      fakes.codec.readResult = const Right(ImportSamples.fileErrorTable);
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(find.textContaining('This file cannot be imported yet'), findsOneWidget);
      expect(find.textContaining('The columns "Price" and "MRP" both mean Price.'), findsOneWidget);
      // A template file goes to the preview, not to "Match your columns".
      expect(find.text('Match your columns'), findsNothing);
      // Nothing would be created, so products without an SKU do not matter.
      expect(find.textContaining('no SKU yet'), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      var button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Nothing to import'));
      expect(button.onPressed, isNull);

      await tapText(tester, 'Choose another file');
      expect(fakes.files.picks, 2);
    });

    testWidgets('a warning on a row with errors is not announced as importable', (tester) async {
      fakes.codec.readResult = Right(SpreadsheetTable(
        sheetName: 'Products',
        headerRowNumber: 1,
        headers: [for (var column in ProductImportColumns.all) column.header],
        rows: const [
          // No price, and a Google Drive page instead of an image.
          SpreadsheetRow(rowNumber: 2, cells: ['BF-SCARF-020', 'Silk Scarf', 'Women', '', 'Women', '', '', '',
            'One size', 'Red', 'https://drive.google.com/file/d/1AbCdEf/view', '', '']),
        ],
      ));
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(chip('Errors (1)'), findsOneWidget);
      expect(find.text('Fill in Price: it is required for a new product.'), findsOneWidget);
      expect(find.textContaining('opens a sharing page'), findsOneWidget);
      expect(find.textContaining('has a warning'), findsNothing);
      expect(find.textContaining('have warnings'), findsNothing);
      expect(find.text('Nothing to import'), findsOneWidget);
    });

    testWidgets('a file that changes nothing says that empty cells keep the current values', (tester) async {
      // Only the SKU of an existing product: e.g. Hidden left empty to show it again.
      fakes.codec.readResult = Right(SpreadsheetTable(
        sheetName: 'Products',
        headerRowNumber: 1,
        headers: [for (var column in ProductImportColumns.all) column.header],
        rows: [
          SpreadsheetRow(rowNumber: 2, cells: [
            for (var column in ProductImportColumns.all)
              column.field == ProductImportField.sku ? 'BF-TSHIRT-001' : '',
          ]),
        ],
      ));
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(chip('No changes (1)'), findsOneWidget);
      expect(find.text('Every row matches your catalog. Empty cells keep the current values: to change a value, '
        'type the new one (e.g. No or 0).'), findsOneWidget);
      var button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Nothing to import'));
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a file the app cannot read shows the reason and a way to choose another', (tester) async {
      fakes.files.pick = Right(SpreadsheetFile(fileName: 'catalog.pdf', bytes: Uint8List.fromList(const [1, 2])));
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(find.text('Choose an Excel (.xlsx) or CSV (.csv) file.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(fakes.codec.reads, isEmpty);

      fakes.files.pick = Right(ImportSamples.file);
      await tapText(tester, 'Choose another file');
      expect(chip('New (3)'), findsOneWidget);
    });

    testWidgets('store data that cannot be loaded can be retried without reading the file again', (tester) async {
      fakes.repository.productsError = 'Could not load products. Check your internet connection.';
      await openImport(tester);
      await tapText(tester, 'Choose file');

      expect(find.text('Could not load products. Check your internet connection.'), findsOneWidget);
      fakes.repository.productsError = null;
      await tapText(tester, 'Try again');

      expect(chip('New (3)'), findsOneWidget);
      expect(fakes.codec.reads, hasLength(1));
    });

    testWidgets('back is blocked while importing', (tester) async {
      var host = await openImport(tester);
      fakes.repository.hold = Completer<void>();
      await tapText(tester, 'Choose file');
      await importAll(tester);

      expect(find.text('Importing products…'), findsOneWidget);
      expect(find.text('2 of 4 rows done'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);
      expect(find.text('Keep this screen open until the import finishes.'), findsOneWidget);

      await tester.pageBack();
      await settle(tester);
      expect(host.popped, isFalse);
      expect(find.text('Importing products…'), findsOneWidget);
      expect(find.text('The import is still running. Keep this screen open until it finishes.'), findsOneWidget);

      fakes.repository.hold!.complete();
      await settle(tester);
      expect(find.text(_sampleSkipped), findsOneWidget);

      // Back now leaves, reporting that products changed.
      await tester.pageBack();
      await settle(tester);
      expect(host.popped, isTrue);
      expect(host.result, isTrue);
    });

    testWidgets('until the first rows are saved the bar moves without a count', (tester) async {
      fakes.repository.holdBeforeProgress = Completer<void>();
      await openImport(tester);
      await tapText(tester, 'Choose file');
      await importAll(tester);

      expect(find.text('Importing products…'), findsOneWidget);
      expect(find.text('Saving 4 rows…'), findsOneWidget);
      expect(find.textContaining('rows done'), findsNothing);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, isNull);

      fakes.repository.holdBeforeProgress!.complete();
      await settle(tester);
      expect(find.text(_sampleSkipped), findsOneWidget);
    });

    testWidgets('rows that fail are listed with the reason, next to the skipped rows', (tester) async {
      const reason = 'BF-DRESS-013 was added by someone else while you were importing. Check the file again.';
      fakes.repository.failures = {8: reason};
      await openImport(tester);
      await tapText(tester, 'Choose file');
      await importAll(tester);

      expect(find.text('Import finished with problems'), findsOneWidget);
      expect(find.text('1 row could not be saved and 2 rows with errors were skipped. Check the reasons below, '
        'then upload the file again: products that were saved show as "No changes", so nothing is added twice.'),
        findsOneWidget);
      expect(stat(tester, 'Created'), '2');
      expect(stat(tester, 'Updated'), '1');
      expect(stat(tester, 'Failed'), '1');
      expect(find.text('Rows that were not saved'), findsOneWidget);
      expect(find.text('Row 8 · BF-DRESS-013 · ${ImportSamples.longTitle}'), findsOneWidget);
      expect(find.text(reason), findsOneWidget);
      expect(find.text('Rows that were skipped'), findsOneWidget);
      expect(find.text('Row 5 · BF-SCARF-011 · Silk Scarf'), findsOneWidget);
      expect(find.text('Row 6 · No SKU · Linen Shirt'), findsOneWidget);
    });

    testWidgets('rows not saved for the same reason are listed once, without "fix them in the file"', (tester) async {
      const lost = 'Not imported: Firebase stopped responding. Check your connection and upload the file again. '
        'Products already saved are matched by their SKU, so nothing is created twice.';
      // 400 new rows; the connection is lost after the first 50.
      fakes.planner.planner = (params) => ProductImportPlan(
        fileName: ImportSamples.fileName,
        sheetName: 'Products',
        updateExisting: params.updateExisting,
        fileErrors: const [],
        notices: const [],
        rows: [
          for (var i = 0; i < 400; i++)
            ProductImportRow(
              rowNumber: i + 2,
              sku: 'BF-ITEM-$i',
              title: 'Item $i',
              action: ProductImportAction.create,
              draft: ProductDraft.empty('import-$i').copyWith(title: 'Item $i', sku: 'BF-ITEM-$i'),
            ),
        ],
      );
      fakes.repository.failures = {for (var row = 52; row <= 401; row++) row: lost};
      await openImport(tester);
      await tapText(tester, 'Choose file');
      await tapText(tester, 'Import 400 products');
      await tapText(tester, 'Import');

      expect(find.text('Import finished with problems'), findsOneWidget);
      expect(find.text('350 rows could not be saved. Check the reason below, then upload the file again: '
        'products that were saved show as "No changes", so nothing is added twice.'), findsOneWidget);
      expect(find.textContaining('Fix them in the file'), findsNothing);
      expect(stat(tester, 'Created'), '50');
      expect(stat(tester, 'Failed'), '350');
      expect(find.text('Rows 52–401 · 350 rows'), findsOneWidget);
      expect(find.text(lost), findsOneWidget);
      expect(find.text('Rows that were skipped'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an import that cannot start shows the error; trying again checks the file again', (tester) async {
      fakes.repository.importError = 'Your session has expired. Sign in again to import products.';
      var revision = AdminCatalogSync.products.value;
      await openImport(tester);
      await tapText(tester, 'Choose file');
      await importAll(tester);

      expect(find.text('Your session has expired. Sign in again to import products.'), findsOneWidget);
      expect(AdminCatalogSync.products.value, revision);

      fakes.repository.importError = null;
      var plans = fakes.planner.calls.length;
      await tapText(tester, 'Try again');
      expect(chip('New (3)'), findsOneWidget);
      expect(fakes.planner.calls.length, plans + 1);
      expect(fakes.codec.reads, hasLength(1));
    });

    testWidgets('"Import another file" opens the file picker again', (tester) async {
      await openImport(tester);
      await tapText(tester, 'Choose file');
      await importAll(tester);
      expect(find.text(_sampleSkipped), findsOneWidget);

      await tapText(tester, 'Import another file');
      expect(fakes.files.picks, 2);
      expect(chip('New (3)'), findsOneWidget);
    });

    for (var size in const [Size(360, 780), Size(1280, 800)]) {
      testWidgets('the result buttons are at least 48 dp tall at ${size.width.toInt()} dp', (tester) async {
        await openImport(tester, size: size);
        await tapText(tester, 'Choose file');
        await importAll(tester);
        expect(buttonHeight(tester, 'Done'), greaterThanOrEqualTo(48));
        expect(buttonHeight(tester, 'Import another file'), greaterThanOrEqualTo(48));
      });
    }

    testWidgets('long SKUs and titles stay inside their row at phone width', (tester) async {
      var sku = 'BF-${'X' * 61}';
      fakes.planner.planner = (params) => ProductImportPlan(
        fileName: ImportSamples.fileName,
        sheetName: 'Products',
        updateExisting: params.updateExisting,
        fileErrors: const [],
        notices: const [],
        rows: [
          ProductImportRow(
            rowNumber: 499,
            sku: sku,
            title: 'Hand Embroidered Festive Cotton Kurta Set ' * 4,
            action: ProductImportAction.invalid,
            errors: const [ProductImportIssue(ProductImportField.images, 'Use at most 8 images.')],
          ),
        ],
      );
      await openImport(tester, size: const Size(360, 780));
      await tapText(tester, 'Choose file');

      expect(tester.takeException(), isNull);
      var headline = tester.widget<Text>(find.textContaining('Row 499 · $sku'));
      expect(headline.maxLines, 2);
      expect(headline.overflow, TextOverflow.ellipsis);

      await tapText(tester, 'Row 499 · $sku · ${'Hand Embroidered Festive Cotton Kurta Set ' * 4}'.trim());
      expect(find.text('Row 499 · SKU $sku'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving without importing reports no change', (tester) async {
      var host = await openImport(tester);
      await tapText(tester, 'Choose file');
      await tester.pageBack();
      await settle(tester);

      expect(host.popped, isTrue);
      expect(host.result, isNot(true));
      expect(fakes.repository.importedRows, isEmpty);
    });
  });
}
