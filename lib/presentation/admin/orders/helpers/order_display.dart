import 'package:babli_fashion/common/helper/cart/cart.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

/// Display values of an order on the admin screens.
extension AdminOrderDisplay on AdminOrderEntity {

  /// True when the owner's profile is gone (deleted account or a profile
  /// tombstone), so no name or email could be joined.
  bool get isCustomerDeleted =>
    (customerName?.trim() ?? '').isEmpty && (customerEmail?.trim() ?? '').isEmpty;

  /// The customer's name, else their email, else "Deleted customer".
  String get customerLabel {
    var name = customerName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    var email = customerEmail?.trim() ?? '';
    if (email.isNotEmpty) return email;
    return 'Deleted customer';
  }

  /// Order date and time, or the raw checkout value when it cannot be parsed.
  String get createdLabel {
    if (createdAt != null) return AdminFormat.dateTime(createdAt);
    var raw = createdDate.trim();
    return raw.isEmpty ? 'Date unknown' : raw;
  }

  /// Recorded total plus the app's flat shipping fee (not stored with the
  /// order; the same rate the cart and checkout add).
  double get grandTotal => recordedTotal + CartHelper.shippingCost;
}

/// Wording of the server price check findings (`PricingIssueType` in
/// functions/src/lib/pricing.ts). The check ran against the catalog when the
/// order was created.
extension AdminPriceIssueDisplay on OrderPriceIssue {

  /// One sentence about the finding, naming the item by its position and
  /// title in [order].
  String describe(AdminOrderEntity order) {
    var item = _itemLabel(order);
    var recordedAmount = recorded;
    var expectedAmount = expected;
    switch (type) {
      case 'invalid-order-total':
        return 'The recorded order total is missing or not a number.';
      case 'invalid-products':
        return 'The order has no items the server could read.';
      case 'item-count-mismatch':
        var count = recordedAmount == null ? '' : ' (${recordedAmount.round()})';
        var listed = expectedAmount == null
          ? 'the items listed'
          : 'the ${AdminFormat.plural(expectedAmount.round(), 'item')} listed';
        return 'The recorded item count$count does not match $listed.';
      case 'invalid-line':
        return '$item could not be read.';
      case 'invalid-product-id':
        return '$item has an invalid product ID.';
      case 'invalid-quantity':
        return '$item has an invalid quantity.';
      case 'invalid-line-total':
        return '$item has no valid line total.';
      case 'product-missing':
        return '$item was not found in the catalog.';
      case 'product-archived':
        return '$item was archived (hidden from the store).';
      case 'invalid-product-price':
        return '$item had no valid price in the catalog.';
      case 'line-total-mismatch':
        if (recordedAmount == null || expectedAmount == null) {
          return '$item: the line total does not match the catalog price.';
        }
        return '$item: line total ${AdminFormat.currency(recordedAmount)}, but the catalog price gives '
          '${AdminFormat.currency(expectedAmount)}.';
      case 'lookup-failed':
        return '$item could not be read from the catalog during the check.';
      case 'line-check-failed':
        return '$item could not be checked.';
      case 'subtotal-mismatch':
        if (recordedAmount == null || expectedAmount == null) {
          return 'The recorded total does not match the catalog prices.';
        }
        return 'Recorded total ${AdminFormat.currency(recordedAmount)}, but the catalog prices add up to '
          '${AdminFormat.currency(expectedAmount)}.';
      default:
        var detail = message ?? type;
        return line == null ? 'Other finding: $detail' : '$item: $detail';
    }
  }

  /// "Item 2 (Classic T-Shirt)"; the product ID when the title is unknown.
  String _itemLabel(AdminOrderEntity order) {
    var index = line;
    if (index == null) return 'An item';
    var title = '';
    if (index < order.products.length) {
      var product = order.products[index];
      if (productId == null || product.productId == productId) title = product.productTitle.trim();
    }
    if (title.isNotEmpty) return 'Item ${index + 1} ($title)';
    var id = productId;
    return id == null ? 'Item ${index + 1}' : 'Item ${index + 1} (product $id)';
  }
}

/// Wording of the admin actions that move an order to a stage.
extension AdminOrderStageActions on OrderStage {

  String get actionLabel {
    switch (this) {
      case OrderStage.placed:
        return 'Mark as placed';
      case OrderStage.confirmed:
        return 'Confirm order';
      case OrderStage.shipped:
        return 'Mark as shipped';
      case OrderStage.delivered:
        return 'Mark as delivered';
      case OrderStage.cancelled:
        return 'Cancel order';
    }
  }

  IconData get actionIcon {
    switch (this) {
      case OrderStage.placed:
        return Icons.receipt_long_outlined;
      case OrderStage.confirmed:
        return Icons.check_circle_outline_rounded;
      case OrderStage.shipped:
        return Icons.local_shipping_outlined;
      case OrderStage.delivered:
        return Icons.inventory_rounded;
      case OrderStage.cancelled:
        return Icons.cancel_outlined;
    }
  }

  String confirmTitle(String code) {
    switch (this) {
      case OrderStage.confirmed:
        return 'Confirm order #$code?';
      case OrderStage.cancelled:
        return 'Cancel order #$code?';
      case OrderStage.placed:
      case OrderStage.shipped:
      case OrderStage.delivered:
        return 'Mark order #$code as ${label.toLowerCase()}?';
    }
  }

  /// Explains what the customer will see. Every change is final because
  /// orders only move forward.
  String get confirmMessage {
    switch (this) {
      case OrderStage.placed:
        return 'The customer will see "$title" in My Orders.';
      case OrderStage.confirmed:
      case OrderStage.shipped:
        return 'The customer will see "$title" in My Orders. Status changes cannot be undone.';
      case OrderStage.delivered:
        return 'The customer will see "$title" in My Orders and the order is complete. '
          'Status changes cannot be undone.';
      case OrderStage.cancelled:
        return 'The customer will see "$title" in My Orders. A cancelled order cannot be reopened.';
    }
  }

  String successMessage(String code) {
    switch (this) {
      case OrderStage.placed:
        return 'Order #$code marked as placed.';
      case OrderStage.confirmed:
        return 'Order #$code confirmed.';
      case OrderStage.shipped:
        return 'Order #$code marked as shipped.';
      case OrderStage.delivered:
        return 'Order #$code marked as delivered.';
      case OrderStage.cancelled:
        return 'Order #$code cancelled.';
    }
  }
}
