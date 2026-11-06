import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/common/widgets/product/product_card.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/cart/widgets/product_ordered_card.dart';
import 'package:babli_fashion/presentation/product_detail/pages/product_detail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

// Photos are optional: products, categories and cart lines without one must
// render a placeholder in the store instead of failing.

ProductEntity _withoutPhotos(ProductEntity p) {
  return ProductEntity(
    categoryId: p.categoryId,
    colors: p.colors,
    createdDate: p.createdDate,
    discountedPrice: p.discountedPrice,
    gender: p.gender,
    images: const [],
    price: p.price,
    sizes: p.sizes,
    productId: p.productId,
    salesNumber: p.salesNumber,
    title: p.title,
    sku: p.sku,
  );
}

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies();
  });

  test('ImageDisplayHelper gives no network image for an empty path', () {
    expect(ImageDisplayHelper.productImage(''), isNull);
    expect(ImageDisplayHelper.categoryImage('  '), isNull);
    expect(ImageDisplayHelper.productImage('https://example.com/a.jpg'), isNotNull);
  });

  for (var mode in bothThemes) {
    testWidgets('product detail without photos renders in the ${mode.name} theme', (tester) async {
      var product = _withoutPhotos(SampleData.products.first);
      await pumpScreen(tester, ProductDetailPage(productEntity: product), mode: mode, name: 'customer/product_detail_no_photos');
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    });

    testWidgets('product card and cart line without photos render in the ${mode.name} theme', (tester) async {
      var product = _withoutPhotos(SampleData.products.first);
      var line = SampleData.line('c1', SampleData.products.first, 1);
      var noPhotoLine = ProductOrderedEntity(
        productId: line.productId,
        productTitle: line.productTitle,
        productQuantity: line.productQuantity,
        productColor: line.productColor,
        productSize: line.productSize,
        productPrice: line.productPrice,
        totalPrice: line.totalPrice,
        productImage: '',
        createdDate: line.createdDate,
        id: line.id,
      );
      await pumpScreen(
        tester,
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SizedBox(width: 180, height: 280, child: ProductCard(productEntity: product)),
              const SizedBox(height: 16),
              ProductOrderedCard(productOrderedEntity: noPhotoLine),
            ],
          ),
        ),
        mode: mode,
        name: 'customer/no_photos_card_and_cart_line',
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.image_outlined), findsNWidgets(2));
    });
  }
}
