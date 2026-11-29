// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'color.dart';

class ProductModel {
  final String categoryId;
  final List < ProductColorModel > colors;
  final Timestamp createdDate;
  final num discountedPrice;
  final int gender;
  final List < String > images;
  final num price;
  final List < String > sizes;
  final String productId;
  final int salesNumber;
  final String title;
  final int ? stock;
  final bool archived;
  final String description;
  final String sku;
  final String subcategoryId;
  final String tryOnImage;

  ProductModel({
    required this.categoryId,
    required this.colors,
    required this.createdDate,
    required this.discountedPrice,
    required this.gender,
    required this.images,
    required this.price,
    required this.sizes,
    required this.productId,
    required this.salesNumber,
    required this.title,
    this.stock,
    this.archived = false,
    this.description = '',
    this.sku = '',
    this.subcategoryId = '',
    this.tryOnImage = '',
  });


  factory ProductModel.fromMap(Map<String, dynamic> map) {
    return ProductModel(
      categoryId: map['categoryId'] as String,
      colors: List<ProductColorModel>.from(
        map['colors'].map((e)=> ProductColorModel.fromMap(e))
      ),
      createdDate: map['createdDate'] as Timestamp,
      discountedPrice: map['discountedPrice'] as num,
      gender: map['gender'] as int,
      images: List < String >.from(
        map['images'].map((e) => e.toString()),
      ),
      price: map['price'] as num,
      sizes: List < String >.from(
        map['sizes'].map((e) => e.toString()),
      ),
      productId: map['productId'] as String,
      salesNumber: map['salesNumber'] as int,
      title: map['title'] as String,
      // Optional fields added for the admin dashboard; older documents do
      // not have them.
      stock: (map['stock'] as num?)?.toInt(),
      archived: map['archived'] == true,
      description: (map['description'] as String?) ?? '',
      // Not a string (e.g. a number typed in the Firebase console): read as
      // no SKU, so the product still shows and the editor asks for one.
      sku: map['sku'] is String ? map['sku'] as String : '',
      // Older documents have none.
      subcategoryId: map['subcategoryId'] is String ? map['subcategoryId'] as String : '',
      // Older documents have none.
      tryOnImage: map['tryOnImage'] is String ? map['tryOnImage'] as String : '',
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'categoryId': categoryId,
      'colors': colors.map((e) => e.toMap()).toList(),
      'createdDate': createdDate,
      'discountedPrice': discountedPrice,
      'gender': gender,
      'images': images.map((e) => e.toString()).toList(),
      'price': price,
      'sizes': sizes.map((e) => e.toString()).toList(),
      'productId': productId,
      'salesNumber': salesNumber,
      'title': title,
      'stock': stock,
      'archived': archived,
      'description': description,
      'sku': sku,
      'subcategoryId': subcategoryId,
      'tryOnImage': tryOnImage,
    };
  }

}

extension ProductXModel on ProductModel {
  ProductEntity toEntity() {
    return ProductEntity(
      categoryId: categoryId,
      colors: colors.map((e) => e.toEntity()).toList(),
      createdDate: createdDate,
      discountedPrice: discountedPrice,
      gender: gender,
      images: images,
      price: price,
      sizes: sizes,
      productId: productId,
      salesNumber: salesNumber,
      title: title,
      stock: stock,
      archived: archived,
      description: description,
      sku: sku,
      subcategoryId: subcategoryId,
      tryOnImage: tryOnImage,
    );
  }
}

extension ProductXEntity on ProductEntity {
  ProductModel fromEntity() {
    return ProductModel(
      categoryId: categoryId,
      colors: colors.map((e) => e.fromEntity()).toList(),
      createdDate: createdDate,
      discountedPrice: discountedPrice,
      gender: gender,
      images: images,
      price: price,
      sizes: sizes,
      productId: productId,
      salesNumber: salesNumber,
      title: title,
      stock: stock,
      archived: archived,
      description: description,
      sku: sku,
      subcategoryId: subcategoryId,
      tryOnImage: tryOnImage,
    );
  }
}
