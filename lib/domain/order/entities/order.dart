import 'package:babli_fashion/domain/order/entities/order_status.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';

class OrderEntity {
  final List < ProductOrderedEntity > products;
  final String createdDate;
  final String shippingAddress;
  final int itemCount;

  /// Item subtotal (without shipping and COD charge).
  final double totalPrice;
  final String code;
  final List<OrderStatusEntity> orderStatus;

  /// Stored at checkout; older orders use the flat 99 and no COD charge.
  final double shippingFee;
  final double codCharge;

  OrderEntity({
    required this.products,
    required this.createdDate,
    required this.shippingAddress,
    required this.itemCount,
    required this.totalPrice,
    required this.code,
    required this.orderStatus,
    this.shippingFee = OrderFees.defaultShippingFee,
    this.codCharge = OrderFees.defaultCodCharge,
   });

  /// What the customer pays: subtotal + shipping + COD charge.
  double get grandTotal => totalPrice + shippingFee + codCharge;
}
