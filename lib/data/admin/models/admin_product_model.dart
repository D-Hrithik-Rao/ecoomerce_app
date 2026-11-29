import 'package:babli_fashion/data/product/models/color.dart';
import 'package:babli_fashion/data/product/models/product.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Conversions between admin product drafts and the existing product schema.
/// Reading and writing go through the customer [ProductModel], so products
/// saved by admins parse in the store exactly like seeded ones.
class AdminProductModel {

  /// Parses a `Products` document with the customer [ProductModel]. The
  /// document id is used as the product id, so admin actions always target
  /// the right document. Returns null (and logs) for a document the store
  /// cannot read.
  static ProductEntity ? tryParse(String productId, Map<String, dynamic> data) {
    try {
      return ProductModel.fromMap({...data, 'productId': productId}).toEntity();
    } catch (error) {
      debugPrint('Admin: skipped product $productId that cannot be read: $error');
      return null;
    }
  }

  /// Every readable product of [docs], newest first.
  static List<ProductEntity> parseAll(Iterable<DocumentSnapshot<Map<String, dynamic>>> docs) {
    var products = <ProductEntity>[];
    for (var doc in docs) {
      var data = doc.data();
      if (data == null) continue;
      var product = tryParse(doc.id, data);
      if (product != null) products.add(product);
    }
    products.sort(compareNewestFirst);
    return products;
  }

  /// Model written for [draft]: trimmed text, normalised SKU, non-empty sizes and images,
  /// prices as doubles, whole-number gender/sales/stock and a Timestamp
  /// `createdDate` (kept when editing, [now] for a new product).
  static ProductModel fromDraft(ProductDraft draft, {Timestamp ? now}) {
    return ProductModel(
      categoryId: draft.categoryId.trim(),
      colors: draft.colors.map((color) => ProductColorModel(
        title: color.title.trim(),
        rgb: List<int>.of(color.rgb),
      )).toList(),
      createdDate: draft.createdDate ?? now ?? Timestamp.now(),
      discountedPrice: draft.discountedPrice.toDouble(),
      gender: draft.gender,
      images: _cleanList(draft.images),
      price: draft.price.toDouble(),
      sizes: _cleanList(draft.sizes),
      productId: draft.productId,
      salesNumber: draft.salesNumber,
      title: draft.title.trim(),
      stock: draft.stock,
      archived: draft.archived,
      description: draft.description.trim(),
      sku: ProductDraftValidator.normalizeSku(draft.sku),
      subcategoryId: draft.subcategoryId.trim(),
      tryOnImage: draft.tryOnImage.trim(),
    );
  }

  /// Copy of [product] with a new archived flag and/or stock. Pass
  /// `updateStock: true` to set [stock] (null = stock not tracked).
  static ProductEntity copy(
    ProductEntity product, {
    bool ? archived,
    bool updateStock = false,
    int ? stock,
  }) {
    return ProductEntity(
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
      stock: updateStock ? stock : product.stock,
      archived: archived ?? product.archived,
      description: product.description,
      sku: product.sku,
      subcategoryId: product.subcategoryId,
      tryOnImage: product.tryOnImage,
    );
  }

  /// Newest first by `createdDate`, then by id.
  static int compareNewestFirst(ProductEntity a, ProductEntity b) {
    var byDate = b.createdDate.compareTo(a.createdDate);
    return byDate != 0 ? byDate : a.productId.compareTo(b.productId);
  }

  static List<String> _cleanList(List<String> values) {
    return values.map((value) => value.trim()).where((value) => value.isNotEmpty).toList();
  }
}
