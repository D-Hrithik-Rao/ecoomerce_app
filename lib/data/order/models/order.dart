// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:babli_fashion/data/order/models/order_status.dart';
import 'package:babli_fashion/domain/order/entities/order.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';

import 'product_ordered.dart';

class OrderModel {
  final List < ProductOrderedModel > products;
  final String createdDate;
  final String shippingAddress;
  final int itemCount;
  final double totalPrice;
  final String code;
  final List<OrderStatusModel> orderStatus;
  final double shippingFee;
  final double codCharge;

  OrderModel({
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


  /// Checkout stamps `code`, `orderStatus`, `shippingFee` and `codCharge`.
  /// Orders placed before that may lack them, so they fall back to a code
  /// derived from the document id (pass it as `orderId`), the initial
  /// "Order Placed" timeline, the flat 99 shipping fee and no COD charge.
  factory OrderModel.fromMap(Map<String, dynamic> map) {
    var products = List < ProductOrderedModel >.from(
      ((map['products'] as List?) ?? const []).map(
        (e) => ProductOrderedModel.fromMap(Map<String, dynamic>.from(e as Map))
      )
    );
    var createdDate = (map['createdDate'] ?? '').toString();
    var rawStatus = map['orderStatus'];
    return OrderModel(
      products: products,
      createdDate: createdDate,
      shippingAddress: (map['shippingAddress'] ?? '').toString(),
      itemCount: map['itemCount'] is num && (map['itemCount'] as num).isFinite
        ? (map['itemCount'] as num).toInt()
        : products.length,
      totalPrice: map['totalPrice'] is num && (map['totalPrice'] as num).isFinite
        ? (map['totalPrice'] as num).toDouble()
        : 0,
      code: map['code'] is String && (map['code'] as String).isNotEmpty
        ? map['code'] as String
        : OrderStageFlow.codeFromOrderId(map['orderId'] as String?),
      orderStatus: rawStatus is List && rawStatus.isNotEmpty
        ? rawStatus.map((e) => OrderStatusModel.fromMap(Map<String, dynamic>.from(e as Map))).toList()
        : OrderStageFlow.initialTimeline(_createdTimestamp(createdDate))
            .map((e) => e.fromEntity())
            .toList(),
      shippingFee: OrderFees.feeOrNull(map['shippingFee']) ?? OrderFees.defaultShippingFee,
      codCharge: OrderFees.feeOrNull(map['codCharge']) ?? OrderFees.defaultCodCharge,
    );
  }

  static Timestamp _createdTimestamp(String createdDate) {
    var parsed = OrderStageFlow.parseCreatedDate(createdDate);
    return parsed == null ? Timestamp.now() : Timestamp.fromDate(parsed);
  }

}

extension OrderXModel on OrderModel {
  OrderEntity toEntity() {
    return OrderEntity(
      products: products.map((e) => e.toEntity()).toList(),
      createdDate: createdDate,
      shippingAddress: shippingAddress,
      itemCount: itemCount,
      totalPrice: totalPrice,
      code: code,
      orderStatus: orderStatus.map((e) => e.toEntity()).toList(),
      shippingFee: shippingFee,
      codCharge: codCharge,
    );
  }
}
