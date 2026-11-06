// ignore_for_file: public_member_api_docs, sort_constructors_first

import 'package:babli_fashion/data/order/models/product_ordered.dart';

import '../../../domain/order/entities/product_ordered.dart';
import '../../../domain/order/order_fees.dart';

class OrderRegistrationReq {
  final List < ProductOrderedEntity > products;
  final String createdDate;
  final String shippingAddress;
  final int itemCount;
  final double totalPrice;

  /// The fees checkout showed (its quote). The order stores exactly these,
  /// so the total the shopper saw is the total recorded. Null: loaded from
  /// the store settings when the order is placed.
  final OrderFees ? fees;

  OrderRegistrationReq({
    required this.products,
    required this.createdDate,
    required this.itemCount,
    required this.totalPrice,
    required this.shippingAddress,
    this.fees,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'products': products.map((e) => e.fromEntity().toMap()).toList(),
      'createdDate': createdDate,
      'itemCount': itemCount,
      'totalPrice': totalPrice,
      'shippingAddress' : shippingAddress
    };
  }

}
