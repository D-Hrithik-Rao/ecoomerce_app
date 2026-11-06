import 'package:babli_fashion/data/product/models/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A `Products` document as the seed script writes it (no admin fields).
  Map<String, dynamic> seeded() {
    return {
      'productId': 'p1',
      'title': 'Classic T-Shirt',
      'categoryId': 'men',
      'price': 999,
      'discountedPrice': 699,
      'salesNumber': 45,
      'gender': 1,
      'createdDate': Timestamp.fromDate(DateTime(2026, 10, 1)),
      'images': ['https://picsum.photos/seed/p1a/600/600'],
      'sizes': ['S', 'M'],
      'colors': [
        {'title': 'Black', 'rgb': [0, 0, 0]},
      ],
    };
  }

  test('a product saved before SKUs existed has no SKU', () {
    var product = ProductModel.fromMap(seeded()).toEntity();
    expect(product.sku, '');
    expect(product.title, 'Classic T-Shirt');
  });

  test('a string SKU is read as stored', () {
    expect(ProductModel.fromMap({...seeded(), 'sku': 'BF-TSHIRT-001'}).sku, 'BF-TSHIRT-001');
  });

  test('an SKU that is not a string does not break the product: it reads as no SKU', () {
    // E.g. typed as a number in the Firebase console. Not "1001": the SKU
    // checks query the string, which would never match this field.
    for (var value in [1001, 12.5, true, null, ['BF-1'], {'code': 'BF-1'}]) {
      var product = ProductModel.fromMap({...seeded(), 'sku': value}).toEntity();
      expect(product.sku, '', reason: '$value');
      expect(product.productId, 'p1', reason: '$value');
    }
  });
}
