import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ProductDraft valid() {
    return ProductDraft.empty('p1').copyWith(
      title: 'Linen Shirt',
      categoryId: 'men',
      gender: 2,
      price: 1499,
      discountedPrice: 999,
      sizes: const ['S', 'M'],
      colors: [ProductColorEntity(title: 'Navy', rgb: [20, 30, 90])],
      images: const ['https://example.com/a.jpg'],
      salesNumber: 3,
      stock: () => 10,
      description: 'Soft and breathable.',
      sku: 'BF-LINEN-01',
    );
  }

  Map<String, String> errorsOf(ProductDraft draft) => ProductDraftValidator.validate(draft);

  void expectOnly(ProductDraft draft, String field, String message) {
    var errors = errorsOf(draft);
    expect(errors.keys, [field], reason: errors.toString());
    expect(errors[field], message);
  }

  test('a complete draft is valid', () {
    expect(errorsOf(valid()), isEmpty);
    expect(errorsOf(valid().copyWith(discountedPrice: 0, stock: () => null, description: '')), isEmpty);
  });

  test('an empty draft reports every required field', () {
    var errors = errorsOf(ProductDraft.empty('p1'));
    expect(errors.keys.toSet(), {
      ProductDraftValidator.fieldTitle,
      ProductDraftValidator.fieldCategory,
      ProductDraftValidator.fieldPrice,
      ProductDraftValidator.fieldSizes,
      ProductDraftValidator.fieldColors,
      ProductDraftValidator.fieldSku,
    });
  });

  test('title', () {
    expectOnly(valid().copyWith(title: '   '), ProductDraftValidator.fieldTitle, 'Enter a product title.');
    expectOnly(valid().copyWith(title: 'x' * 121), ProductDraftValidator.fieldTitle, 'Keep the title under 120 characters.');
    expect(errorsOf(valid().copyWith(title: 'x' * 120)), isEmpty);
  });

  test('category and gender', () {
    expectOnly(valid().copyWith(categoryId: ' '), ProductDraftValidator.fieldCategory, 'Choose a category.');
    const message = 'Choose who the product is for: Men, Women, Unisex, Boys, Girls or Kids.';
    expectOnly(valid().copyWith(gender: 0), ProductDraftValidator.fieldGender, message);
    expectOnly(valid().copyWith(gender: 7), ProductDraftValidator.fieldGender, message);
    // 1 Men, 2 Women, 3 Unisex, 4 Boys, 5 Girls, 6 Kids.
    for (var gender = 1; gender <= 6; gender++) {
      expect(errorsOf(valid().copyWith(gender: gender)), isEmpty, reason: 'gender $gender');
    }
  });

  test('price', () {
    expectOnly(valid().copyWith(price: 0, discountedPrice: 0), ProductDraftValidator.fieldPrice, 'Price must be greater than 0.');
    expectOnly(valid().copyWith(price: -5, discountedPrice: 0), ProductDraftValidator.fieldPrice, 'Price must be greater than 0.');
    expectOnly(valid().copyWith(price: double.nan, discountedPrice: 0), ProductDraftValidator.fieldPrice, 'Price must be greater than 0.');
    expectOnly(valid().copyWith(price: 10000001, discountedPrice: 0), ProductDraftValidator.fieldPrice, 'Price is too high.');
    expect(errorsOf(valid().copyWith(price: 10000000, discountedPrice: 0)), isEmpty);
  });

  test('discounted price', () {
    expectOnly(valid().copyWith(discountedPrice: -1), ProductDraftValidator.fieldDiscountedPrice, 'Discounted price cannot be negative.');
    expectOnly(valid().copyWith(discountedPrice: double.infinity), ProductDraftValidator.fieldDiscountedPrice, 'Discounted price cannot be negative.');
    expectOnly(
      valid().copyWith(discountedPrice: 1499),
      ProductDraftValidator.fieldDiscountedPrice,
      'Discounted price must be lower than the price (use 0 for no discount).',
    );
    expectOnly(
      valid().copyWith(discountedPrice: 2000),
      ProductDraftValidator.fieldDiscountedPrice,
      'Discounted price must be lower than the price (use 0 for no discount).',
    );
  });

  test('sizes', () {
    expectOnly(valid().copyWith(sizes: const []), ProductDraftValidator.fieldSizes, 'Add at least one size.');
    expectOnly(valid().copyWith(sizes: const [' ']), ProductDraftValidator.fieldSizes, 'Add at least one size.');
    expectOnly(valid().copyWith(sizes: const ['S', '']), ProductDraftValidator.fieldSizes, 'Sizes cannot be empty.');
    expectOnly(valid().copyWith(sizes: List.generate(61, (i) => 'S$i')), ProductDraftValidator.fieldSizes, 'Use at most 60 sizes.');
    expectOnly(valid().copyWith(sizes: ['x' * 33]), ProductDraftValidator.fieldSizes, 'Keep each size under 32 characters.');
    expect(errorsOf(valid().copyWith(sizes: List.generate(60, (i) => 'S$i'))), isEmpty);
  });

  test('colors', () {
    const message = 'Every color needs a name and an RGB value (0-255).';
    expectOnly(valid().copyWith(colors: const []), ProductDraftValidator.fieldColors, 'Add at least one color.');
    expectOnly(
      valid().copyWith(colors: List.generate(9, (i) => ProductColorEntity(title: 'C$i', rgb: [i, i, i]))),
      ProductDraftValidator.fieldColors,
      'Use at most 8 colors.',
    );
    expectOnly(valid().copyWith(colors: [ProductColorEntity(title: ' ', rgb: [0, 0, 0])]), ProductDraftValidator.fieldColors, message);
    expectOnly(valid().copyWith(colors: [ProductColorEntity(title: 'x' * 65, rgb: [0, 0, 0])]), ProductDraftValidator.fieldColors, message);
    expectOnly(valid().copyWith(colors: [ProductColorEntity(title: 'Red', rgb: [255, 0])]), ProductDraftValidator.fieldColors, message);
    expectOnly(valid().copyWith(colors: [ProductColorEntity(title: 'Red', rgb: [256, 0, 0])]), ProductDraftValidator.fieldColors, message);
    expectOnly(valid().copyWith(colors: [ProductColorEntity(title: 'Red', rgb: [-1, 0, 0])]), ProductDraftValidator.fieldColors, message);
  });

  test('images', () {
    // Photos are optional.
    expect(errorsOf(valid().copyWith(images: const [])), isEmpty);
    expectOnly(
      valid().copyWith(images: List.generate(9, (i) => 'https://example.com/$i.jpg')),
      ProductDraftValidator.fieldImages,
      'Use at most 8 images.',
    );
    expectOnly(valid().copyWith(images: const ['https://example.com/a.jpg', ' ']), ProductDraftValidator.fieldImages, 'Remove empty image entries.');
  });

  test('SKU is required on every save', () {
    const message = 'Enter an SKU code, e.g. BF-TSHIRT-001.';
    expectOnly(valid().copyWith(sku: ''), ProductDraftValidator.fieldSku, message);
    expectOnly(valid().copyWith(sku: '   '), ProductDraftValidator.fieldSku, message);
    expectOnly(valid().copyWith(sku: '\t\n'), ProductDraftValidator.fieldSku, message);
    // An existing product created before SKUs existed cannot be saved without one.
    expectOnly(ProductDraft.fromEntity(ProductDraftFixtures.legacyProduct()), ProductDraftValidator.fieldSku, message);
  });

  test('SKU normalisation: whitespace removed, upper case', () {
    expect(ProductDraftValidator.normalizeSku(' bf tee  01 '), 'BFTEE01');
    expect(ProductDraftValidator.normalizeSku('bf-tee/01.x_2'), 'BF-TEE/01.X_2');
    expect(ProductDraftValidator.normalizeSku('\tbf\n01\u00A0x'), 'BF01X');
    expect(ProductDraftValidator.normalizeSku(''), '');
    // The validator checks the normalised form, so lower case and inner
    // spaces are fine.
    expect(errorsOf(valid().copyWith(sku: ' bf linen 01 ')), isEmpty);
  });

  test('SKU characters: letters, digits and - _ . /, starting with a letter or digit', () {
    const message = 'Use only letters, digits and - _ . / in the SKU, starting with a letter or digit.';
    for (var sku in ['BF-TSHIRT-001', 'bf_tee.01/xl', '9', 'A-', 'X/Y/Z']) {
      expect(errorsOf(valid().copyWith(sku: sku)), isEmpty, reason: sku);
    }
    for (var sku in ['-BF001', '_BF', '.BF', '/BF', 'BF#001', 'BF,001', 'BF+1', 'BF:1', 'ब्लू', 'BF\u200B1', 'TEE—1']) {
      expectOnly(valid().copyWith(sku: sku), ProductDraftValidator.fieldSku, message);
    }
  });

  test('SKU length: at most 64 characters after normalising', () {
    expect(errorsOf(valid().copyWith(sku: 'A' * 64)), isEmpty);
    expect(errorsOf(valid().copyWith(sku: '${'A' * 32} ${'B' * 32}')), isEmpty);
    expectOnly(valid().copyWith(sku: 'A' * 65), ProductDraftValidator.fieldSku, 'Keep the SKU under 64 characters.');
  });

  test('an SKU used by another product: the repository message and how the editor recognises it', () {
    var message = ProductDraftValidator.skuInUse('BF-001', '"Blue Shirt"');
    expect(message, 'SKU "BF-001" is already used by "Blue Shirt". Use a different SKU.');
    expect(ProductDraftValidator.isSkuInUse(message), isTrue);
    expect(ProductDraftValidator.isSkuInUse(ProductDraftValidator.skuInUse('BF/2.A_B', 'another product')), isTrue);
    expect(ProductDraftValidator.isSkuInUse('Enter an SKU code, e.g. BF-TSHIRT-001.'), isFalse);
    expect(ProductDraftValidator.isSkuInUse('You do not have permission to do this.'), isFalse);
  });

  test('sales, stock and description', () {
    expectOnly(valid().copyWith(salesNumber: -1), ProductDraftValidator.fieldSalesNumber, 'Sales count cannot be negative.');
    expectOnly(valid().copyWith(stock: () => -1), ProductDraftValidator.fieldStock, 'Stock cannot be negative.');
    expect(errorsOf(valid().copyWith(stock: () => 0)), isEmpty);
    expectOnly(
      valid().copyWith(description: 'x' * 2001),
      ProductDraftValidator.fieldDescription,
      'Keep the description under 2000 characters.',
    );
  });
}

/// Products as stored before SKUs existed.
class ProductDraftFixtures {
  static ProductEntity legacyProduct() {
    return ProductEntity(
      categoryId: 'men',
      colors: [ProductColorEntity(title: 'Navy', rgb: [20, 30, 90])],
      createdDate: Timestamp.fromDate(DateTime(2026, 1, 1)),
      discountedPrice: 0,
      gender: 1,
      images: const ['https://example.com/a.jpg'],
      price: 999,
      sizes: const ['M'],
      productId: 'legacy',
      salesNumber: 4,
      title: 'Classic Tee',
    );
  }
}
