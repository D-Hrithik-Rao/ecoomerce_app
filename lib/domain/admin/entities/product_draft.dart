import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

/// Editable form of a product. Saved through the existing product schema, so
/// products created by admins appear in the customer app unchanged.
class ProductDraft {
  /// Document id and `productId` field. Generated up front for new products
  /// so images can be uploaded before the first save.
  final String productId;
  final bool isNew;
  final String title;
  final String categoryId;

  /// Subcategory of [categoryId]; '' for none.
  final String subcategoryId;

  /// A [ProductGender] code: 1 = Men, 2 = Women, 3 = Unisex, 4 = Boys,
  /// 5 = Girls, 6 = Kids.
  final int gender;
  final num price;

  /// 0 means no discount; otherwise it must be lower than [price].
  final num discountedPrice;
  final List<String> sizes;
  final List<ProductColorEntity> colors;

  /// Image URLs (Storage download URLs or other http URLs); may be empty. The
  /// customer app shows the first one on product cards, or a placeholder.
  final List<String> images;
  final int salesNumber;

  /// `null` = stock not tracked.
  final int ? stock;
  final bool archived;
  final String description;

  /// Kept when editing; set when the product is first saved.
  final Timestamp ? createdDate;

  /// Store product code: required to save, unique, stored upper case (see
  /// ProductDraftValidator.normalizeSku). '' for products created before
  /// SKUs existed, until an admin adds one.
  final String sku;

  /// https link to the try-on image (garment only, transparent PNG); '' for
  /// none.
  final String tryOnImage;

  const ProductDraft({
    required this.productId,
    required this.isNew,
    required this.title,
    required this.categoryId,
    required this.gender,
    required this.price,
    required this.discountedPrice,
    required this.sizes,
    required this.colors,
    required this.images,
    required this.salesNumber,
    required this.stock,
    required this.archived,
    required this.description,
    required this.createdDate,
    this.sku = '',
    this.subcategoryId = '',
    this.tryOnImage = '',
  });

  factory ProductDraft.empty(String productId) {
    return ProductDraft(
      productId: productId,
      isNew: true,
      title: '',
      categoryId: '',
      gender: 1,
      price: 0,
      discountedPrice: 0,
      sizes: const [],
      colors: const [],
      images: const [],
      salesNumber: 0,
      stock: null,
      archived: false,
      description: '',
      createdDate: null,
    );
  }

  factory ProductDraft.fromEntity(ProductEntity product) {
    return ProductDraft(
      productId: product.productId,
      isNew: false,
      title: product.title,
      categoryId: product.categoryId,
      gender: product.gender,
      price: product.price,
      discountedPrice: product.discountedPrice,
      sizes: List.of(product.sizes),
      colors: List.of(product.colors),
      images: List.of(product.images),
      salesNumber: product.salesNumber,
      stock: product.stock,
      archived: product.archived,
      description: product.description,
      createdDate: product.createdDate,
      sku: product.sku,
      subcategoryId: product.subcategoryId,
      tryOnImage: product.tryOnImage,
    );
  }

  ProductDraft copyWith({
    String ? title,
    String ? categoryId,
    int ? gender,
    num ? price,
    num ? discountedPrice,
    List<String> ? sizes,
    List<ProductColorEntity> ? colors,
    List<String> ? images,
    int ? salesNumber,
    int ? Function() ? stock,
    bool ? archived,
    String ? description,
    String ? sku,
    String ? subcategoryId,
    String ? tryOnImage,
  }) {
    return ProductDraft(
      productId: productId,
      isNew: isNew,
      title: title ?? this.title,
      categoryId: categoryId ?? this.categoryId,
      gender: gender ?? this.gender,
      price: price ?? this.price,
      discountedPrice: discountedPrice ?? this.discountedPrice,
      sizes: sizes ?? this.sizes,
      colors: colors ?? this.colors,
      images: images ?? this.images,
      salesNumber: salesNumber ?? this.salesNumber,
      stock: stock != null ? stock() : this.stock,
      archived: archived ?? this.archived,
      description: description ?? this.description,
      createdDate: createdDate,
      sku: sku ?? this.sku,
      subcategoryId: subcategoryId ?? this.subcategoryId,
      tryOnImage: tryOnImage ?? this.tryOnImage,
    );
  }
}

/// Editable form of a category in the existing `Categories` collection.
class CategoryDraft {
  /// `null` when creating; the id is then derived from the title.
  final String ? categoryId;
  final String title;

  /// Image URL (Storage download URL or other http URL).
  final String image;

  /// Parent category id for a subcategory; '' for a top-level category.
  final String parentId;

  const CategoryDraft({
    required this.categoryId,
    required this.title,
    required this.image,
    this.parentId = '',
  });

  bool get isNew => categoryId == null;
}
