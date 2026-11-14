import 'package:babli_fashion/presentation/admin/products/pages/admin_product_import.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/erp_samples.dart';
import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/test_app.dart';

/// Tall enough for most of "Match your columns"; still phone width.
const _tallPhone = Size(360, 2400);

void main() {
  setUpScreenTests();

  late FakeImport fakes;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    fakes = setUpFakeImport(read: Right(ErpSamples.table));
  });

  Future<void> open(WidgetTester tester) async {
    await pumpPushedPage(tester, () => AdminProductImportPage(files: fakes.files), size: _tallPhone);
    await tester.tap(find.text('Choose file'));
    await settle(tester);
  }

  Finder list() => find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 300, scrollable: list());
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Opens the drop-down [key] and picks [option].
  Future<void> pick(WidgetTester tester, String key, String option) async {
    var dropdown = find.byKey(Key(key));
    await reveal(tester, dropdown);
    await tester.tap(dropdown);
    await settle(tester);
    await tester.tap(find.text(option).last);
    await settle(tester);
  }

  FilledButton bottomButton(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

  testWidgets('an ERP export opens "Match your columns" with the columns suggested', (tester) async {
    await open(tester);

    expect(find.text('Match your columns'), findsOneWidget);
    expect(find.text('Header row'), findsOneWidget);
    expect(find.textContaining("This file doesn't use the app's template"), findsOneWidget);
    expect(find.text('Row 3: SNO., SYSTEM ITEM CODE, ITEM CODE, BRAND NAME'), findsOneWidget);
    // The suggested columns, with an example value.
    expect(find.text('MRP · e.g. 499'), findsOneWidget);
    expect(find.text('PACK NAME · e.g. 01'), findsOneWidget);
    expect(find.text('SHADE NAME · e.g. BLUE'), findsOneWidget);
    // Grouping is on, so the SKU comes from the group.
    expect(find.text('Made from the grouping column, e.g. DEMO-KURTA-101'), findsOneWidget);

    await reveal(tester, find.byKey(const Key('mapping-product-count')));
    expect(find.text('15 rows → 8 products'), findsOneWidget);

    // UNIFORM is not a gender: the preview waits for it.
    expect(bottomButton(tester, 'Preview 8 products').onPressed, isNull);
    expect(find.text('One choice is still missing (see above).'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('matching the open value enables the preview, which shows the grouped products', (tester) async {
    await open(tester);
    await pick(tester, 'mapping-gender-uniform', 'Kids');
    expect(bottomButton(tester, 'Preview 8 products').onPressed, isNotNull);

    await tester.tap(find.text('Preview 8 products'));
    await settle(tester);

    expect(find.text('Columns matched'), findsOneWidget);
    expect(find.textContaining('15 rows → 8 products.'), findsOneWidget);
    expect(find.textContaining('2 have prices that vary by size'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Price varies (2)'), findsOneWidget);
    expect(find.textContaining('Rows 4, 5, 6 · DEMO-KURTA-101 · '), findsOneWidget);
    expect(find.textContaining('Price varies by size (₹499 to ₹549)'), findsOneWidget);

    // Only the products whose prices vary.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Price varies (2)'));
    await settle(tester);
    expect(find.textContaining('DEMO-FROCK-22'), findsNothing);
    expect(find.textContaining('DEMO-TSHIRT-HOUSE-K.G-TO-10TH'), findsOneWidget);

    // Back to the matching.
    await tester.tap(find.text('Change column matching'));
    await settle(tester);
    expect(find.text('Match your columns'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning grouping off asks for the SKU column, which is suggested', (tester) async {
    await open(tester);
    await reveal(tester, find.byKey(const Key('mapping-group-switch')));
    await tester.tap(find.byKey(const Key('mapping-group-switch')));
    await settle(tester);

    expect(find.text('15 rows → 15 products'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('mapping-column-sku')), -300, scrollable: list());
    expect(find.text('ITEM CODE · e.g. ZX0001'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another header row can be chosen', (tester) async {
    await open(tester);
    await pick(tester, 'mapping-header-row', 'Row 2: ITEM MASTER WEBSITE, ITEM MASTER WEBSITE, ITEM MASTER WEBSITE, ITEM MASTER WEBSITE');
    expect(find.textContaining('Row 2: ITEM MASTER WEBSITE'), findsOneWidget);
    // No column has a known name in that row, so the fields are not matched
    // and the old header row is a data row.
    expect(find.text('Made from the grouping column, e.g. DEMO-KURTA-101'), findsNothing);
    var preview = tester.widget<FilledButton>(find.ancestor(
      of: find.textContaining('Preview '), matching: find.byType(FilledButton)));
    expect(preview.onPressed, isNull);
    expect(find.textContaining('choices are still missing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file with the saved layout opens the preview right away', (tester) async {
    fakes.mappings.saved = ErpSamples.mapping;
    await open(tester);
    expect(find.text('Match your columns'), findsNothing);
    expect(find.text('Columns matched as last time'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Import 7 products'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
