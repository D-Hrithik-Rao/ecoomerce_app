import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/product_filters.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_import.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_products.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_product_tile.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/inventory_tile.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

/// Tall enough to build every product tile.
const _tall = Size(390, 2400);

class _EmptyCatalogRepository extends FakeAdminProductRepository {
  @override
  Future<Either<String, List<ProductEntity>>> getProducts() async => const Right([]);
}

/// One product with the longest SKU the editor allows.
class _LongSkuRepository extends FakeAdminProductRepository {
  static final sku = 'BF-${'W' * 61}';

  @override
  Future<Either<String, List<ProductEntity>>> getProducts() async => Right([
    SampleData.product('long', 'Hand Embroidered Festive Cotton Kurta Set with Dupatta', 'women', 4599,
      gender: 2, stock: 4, sku: sku),
  ]);
}

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies(admin: true);
  });

  Future<void> pumpProducts(WidgetTester tester, {Size size = _tall}) {
    return pumpScreen(tester, const AdminProductsPage(),
      mode: ThemeMode.light, name: 'test/products_sku', size: size);
  }

  Finder tileOf(String title) => find.ancestor(of: find.text(title), matching: find.byType(AdminProductTile));

  Finder inventoryTileOf(String title) => find.ancestor(of: find.text(title), matching: find.byType(InventoryTile));

  group('matchesQuery', () {
    var tshirt = SampleData.products.first;
    var legacy = SampleData.legacyProduct;

    test('finds part of the SKU, ignoring case and spaces', () {
      expect(matchesQuery(tshirt, 'BF-TSHIRT-001'), isTrue);
      expect(matchesQuery(tshirt, 'bf-tshirt'), isTrue);
      expect(matchesQuery(tshirt, '  Bf-TShirt-0 01 '), isTrue);
      expect(matchesQuery(tshirt, 'tshirt-001'), isTrue);
      expect(matchesQuery(tshirt, 'BF-JACKET'), isFalse);
    });

    test('still finds titles and exact product ids', () {
      expect(matchesQuery(tshirt, 'classic'), isTrue);
      expect(matchesQuery(tshirt, 'p1'), isTrue);
      expect(matchesQuery(legacy, 'knit'), isTrue);
      expect(matchesQuery(legacy, 'BF'), isFalse);
      expect(matchesQuery(legacy, ''), isTrue);
    });
  });

  testWidgets('searching the catalog by SKU', (tester) async {
    await pumpProducts(tester);
    await tester.enterText(find.byType(TextField).first, ' bf-tshirt ');
    await settle(tester);

    expect(find.text('Classic T-Shirt'), findsOneWidget);
    expect(find.text('Denim Jacket'), findsNothing);
    expect(find.text('1 of 6 products'), findsOneWidget);
  });

  testWidgets('catalog and inventory tiles show the SKU when there is one', (tester) async {
    await pumpProducts(tester);

    expect(find.descendant(of: tileOf('Classic T-Shirt'), matching: find.text('SKU BF-TSHIRT-001')), findsOneWidget);
    expect(find.descendant(of: tileOf('Denim Jacket'), matching: find.text('SKU BF-JACKET-002')), findsOneWidget);
    expect(find.descendant(of: tileOf('Knit Sweater'), matching: find.textContaining('SKU')), findsNothing);

    await tester.tap(find.text('Inventory'));
    await settle(tester);
    expect(find.descendant(of: inventoryTileOf('Classic T-Shirt'), matching: find.text('SKU BF-TSHIRT-001')),
      findsOneWidget);
    expect(find.descendant(of: inventoryTileOf('Knit Sweater'), matching: find.textContaining('SKU')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 64-character SKU is cut short on tiles at phone width', (tester) async {
    sl.registerSingleton<AdminProductRepository>(_LongSkuRepository());
    await pumpProducts(tester, size: const Size(360, 780));

    var catalogSku = tester.widget<Text>(find.text('SKU ${_LongSkuRepository.sku}'));
    expect(catalogSku.maxLines, 1);
    expect(catalogSku.overflow, TextOverflow.ellipsis);

    await tester.tap(find.text('Inventory'));
    await settle(tester);
    var inventorySku = tester.widget<Text>(
      find.descendant(of: find.byType(InventoryTile), matching: find.text('SKU ${_LongSkuRepository.sku}')));
    expect(inventorySku.maxLines, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stock and visibility quick actions work for a product without an SKU', (tester) async {
    await pumpProducts(tester);

    // Hide it from the store.
    await tester.tap(find.descendant(of: tileOf('Knit Sweater'), matching: find.byTooltip('Product actions')));
    await settle(tester);
    await tester.tap(find.text('Archive (hide from store)'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await settle(tester);
    expect(find.text('"Knit Sweater" is archived and hidden from the store. You can restore it at any time.'),
      findsOneWidget);

    // Start tracking its stock.
    await tester.tap(find.text('Inventory'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Include archived'));
    await settle(tester);
    var trackButton = find.descendant(of: inventoryTileOf('Knit Sweater'), matching: find.text('Track stock'));
    await tester.ensureVisible(trackButton);
    await tester.tap(trackButton);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.tap(find.widgetWithText(FilledButton, 'Start tracking'));
    await settle(tester);
    expect(find.text('Stock for "Knit Sweater" set to 5.'), findsOneWidget);
  });

  testWidgets('the app bar opens the bulk upload', (tester) async {
    await pumpProducts(tester);
    await tester.tap(find.byTooltip('Bulk upload'));
    await settle(tester);

    expect(find.byType(AdminProductImportPage), findsOneWidget);
    expect(find.text('Download template'), findsOneWidget);
  });

  testWidgets('below 360 dp "Add product" and "Bulk upload" share one menu, so the title fits', (tester) async {
    await pumpProducts(tester, size: const Size(320, 640));

    expect(find.byTooltip('Bulk upload'), findsNothing);
    var title = find.text('Products');
    var titleText = tester.widget<Text>(title);
    var painter = TextPainter(
      text: TextSpan(text: 'Products', style: DefaultTextStyle.of(tester.element(title)).style.merge(titleText.style)),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(tester.getSize(title).width, greaterThanOrEqualTo(painter.width));

    await tester.tap(find.byTooltip('Add products'));
    await settle(tester);
    expect(find.text('Add product'), findsOneWidget);
    await tester.tap(find.text('Bulk upload'));
    await settle(tester);
    expect(find.byType(AdminProductImportPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty catalog offers the bulk upload', (tester) async {
    sl.registerSingleton<AdminProductRepository>(_EmptyCatalogRepository());
    await pumpProducts(tester, size: const Size(360, 780));

    expect(find.text('No products yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Bulk upload'));
    await settle(tester);
    expect(find.byType(AdminProductImportPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the product list reloads after an import', (tester) async {
    var fakes = setUpFakeImport();
    await pumpProducts(tester);
    await tester.tap(find.byTooltip('Bulk upload'));
    await settle(tester);

    await tester.tap(find.text('Choose file'));
    await settle(tester);
    var importButton = find.text('Import 4 products');
    await tester.ensureVisible(importButton);
    await tester.tap(importButton);
    await settle(tester);
    await tester.tap(find.text('Import'));
    await settle(tester);
    expect(find.text('Import finished: 2 rows skipped'), findsOneWidget);

    var loads = fakes.repository.productLoads;
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.byType(AdminProductImportPage), findsNothing);
    expect(find.byType(AdminProductTile), findsWidgets);
    expect(fakes.repository.productLoads, greaterThan(loads));
  });
}
