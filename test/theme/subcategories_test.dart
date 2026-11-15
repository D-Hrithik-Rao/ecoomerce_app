import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/repository/category.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/repository/product.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/page_host.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

// The store with subcategories: "Men" has "Polo" and "Jeans".

final _polo = CategoryEntity(categoryId: 'polo', title: 'Polo', image: '', parentId: 'men');
final _jeans = CategoryEntity(categoryId: 'jeans', title: 'Jeans', image: '', parentId: 'men');

class _Categories extends FakeCategoryRepository {
  @override
  Future<Either> getCategories() async => Right([...SampleData.categories, _polo, _jeans]);
}

ProductEntity _filed(ProductEntity product, String subcategoryId) => ProductEntity(
  categoryId: product.categoryId,
  colors: product.colors,
  createdDate: product.createdDate,
  discountedPrice: product.discountedPrice,
  gender: product.gender,
  images: product.images,
  price: product.price,
  sizes: product.sizes,
  productId: product.productId,
  salesNumber: product.salesNumber,
  title: product.title,
  stock: product.stock,
  archived: product.archived,
  description: product.description,
  sku: product.sku,
  subcategoryId: subcategoryId,
);

class _Products extends FakeProductRepository {
  /// Men: the T-shirt is a Polo, the jacket has no subcategory.
  @override
  Future<Either> getProductsByCategoryId(String categoryId) async => Right(categoryId == 'men'
    ? [_filed(SampleData.products[0], 'polo'), SampleData.products[1]]
    : <ProductEntity>[]);
}

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies();
    sl.registerSingleton<CategoryRepository>(_Categories());
    sl.registerSingleton<ProductRepository>(_Products());
  });

  Finder chip(String label) => find.widgetWithText(ChoiceChip, label);

  testWidgets('a category page shows its subcategories as chips that filter its products', (tester) async {
    await pumpPushedPage(tester, () => CategoryProductsPage(categoryEntity: SampleData.categories.first));
    await settle(tester);

    expect(chip('All'), findsOneWidget);
    expect(chip('Polo'), findsOneWidget);
    expect(chip('Jeans'), findsOneWidget);
    expect(find.text('2 products'), findsOneWidget);

    await tester.tap(chip('Polo'));
    await settle(tester);
    expect(find.text('1 product'), findsOneWidget);
    expect(find.text('Classic T-Shirt'), findsOneWidget);
    expect(find.text('Denim Jacket'), findsNothing);

    await tester.tap(chip('Jeans'));
    await settle(tester);
    expect(find.text('No products here yet'), findsOneWidget);

    await tester.tap(chip('All'));
    await settle(tester);
    expect(find.text('2 products'), findsOneWidget);
  });

  testWidgets('opened with a subcategory, it shows the parent\'s products with that subcategory chosen',
      (tester) async {
    await pumpPushedPage(tester, () => CategoryProductsPage(categoryEntity: _polo));
    await settle(tester);

    expect(tester.widget<ChoiceChip>(chip('Polo')).selected, isTrue);
    expect(find.text('1 product'), findsOneWidget);
    expect(find.text('Classic T-Shirt'), findsOneWidget);
  });

  testWidgets('a category without subcategories shows no chips', (tester) async {
    await pumpPushedPage(tester, () => CategoryProductsPage(categoryEntity: SampleData.categories[1]));
    await settle(tester);
    expect(find.byKey(const Key('subcategory-chips')), findsNothing);
  });

  testWidgets('the store lists only top-level categories', (tester) async {
    await pumpPushedPage(tester, () => const AllCategoriesPage());
    await settle(tester);
    expect(find.text('Men'), findsOneWidget);
    expect(find.text('Polo'), findsNothing);
    expect(find.text('Jeans'), findsNothing);
  });
}
