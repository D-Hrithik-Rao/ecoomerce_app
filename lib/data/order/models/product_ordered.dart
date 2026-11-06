// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';

class ProductOrderedModel {
  final String productId;
  final String productTitle;
  final int productQuantity;
  final String productColor;
  final String productSize;
  final double productPrice;
  final double totalPrice;
  final String productImage;
  final String createdDate;
  final String id;

  ProductOrderedModel({
    required this.productId,
    required this.productTitle,
    required this.productQuantity,
    required this.productColor,
    required this.productSize,
    required this.productPrice,
    required this.totalPrice,
    required this.productImage,
    required this.createdDate,
    required this.id
  });


  factory ProductOrderedModel.fromMap(Map<String, dynamic> map) {
    // Numbers are read as num: Firestore returns whole-number doubles as int
    // on some platforms.
    return ProductOrderedModel(
      productId: (map['productId'] ?? '').toString(),
      productTitle: (map['productTitle'] ?? '').toString(),
      productQuantity: _finiteInt(map['productQuantity']),
      productColor: (map['productColor'] ?? '').toString(),
      productSize: (map['productSize'] ?? '').toString(),
      productPrice: _finiteDouble(map['productPrice']),
      totalPrice: _finiteDouble(map['totalPrice']),
      productImage: (map['productImage'] ?? '').toString(),
      createdDate: (map['createdDate'] ?? '').toString(),
      id: (map['id'] ?? '').toString(),
    );
  }


  static int _finiteInt(Object ? value) =>
    value is num && value.isFinite ? value.toInt() : 0;

  static double _finiteDouble(Object ? value) =>
    value is num && value.isFinite ? value.toDouble() : 0;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'productId': productId,
      'productTitle': productTitle,
      'productQuantity': productQuantity,
      'productColor': productColor,
      'productSize': productSize,
      'productPrice': productPrice,
      'totalPrice': totalPrice,
      'productImage': productImage,
      'createdDate': createdDate,
      'id': id,
    };
  }

}

extension ProductOrderedXModel on ProductOrderedModel {
  ProductOrderedEntity toEntity() {
    return ProductOrderedEntity(
      productId: productId, 
      productTitle: productTitle, 
      productQuantity: productQuantity, 
      productColor: productColor, 
      productSize: productSize, 
      productPrice: productPrice, 
      totalPrice: totalPrice, 
      productImage: productImage, 
      createdDate: createdDate,
      id: id
    );
  }
}

extension ProductOrderedXEntity on ProductOrderedEntity {
  ProductOrderedModel fromEntity() {
    return ProductOrderedModel(
      productId: productId, 
      productTitle: productTitle, 
      productQuantity: productQuantity, 
      productColor: productColor, 
      productSize: productSize, 
      productPrice: productPrice, 
      totalPrice: totalPrice, 
      productImage: productImage, 
      createdDate: createdDate,
      id: id
    );
  }
}