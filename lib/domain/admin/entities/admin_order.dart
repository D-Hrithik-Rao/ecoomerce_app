import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/entities/order_status.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';

/// An order created by checkout at `Businesses/{bid}/Orders/{orderId}`, as
/// seen by admins. [userId] is the owner (the order's `userId` field).
class AdminOrderEntity {
  final String orderId;
  final String userId;
  final String code;
  final OrderStage stage;

  /// False while the order has no `status` field yet (no admin update and no
  /// backend stamp); [stage] is then derived.
  final bool hasStoredStatus;

  /// Raw `createdDate` string written at checkout.
  final String createdDate;
  final DateTime ? createdAt;
  final DateTime ? updatedAt;
  final String shippingAddress;
  final int itemCount;

  /// `totalPrice` as written by the customer's app at checkout: the items
  /// subtotal, without shipping or COD charge. Not payment-verified.
  final double recordedTotal;

  /// Stored with the order at checkout; orders placed before that show the
  /// old flat rate (99) and no COD charge (see OrderFees).
  final double shippingFee;
  final double codCharge;
  final List<ProductOrderedEntity> products;
  final List<OrderStatusEntity> timeline;
  final String ? cancelReason;

  /// Joined from the owner's `Users` document; null when it no longer exists.
  final String ? customerName;
  final String ? customerEmail;

  /// The server's price check of the order. Only loaded when a single order
  /// is read (`AdminOrderRepository.getOrder` and `updateStage`), never for
  /// lists. Null when it was not loaded, does not exist (the admin Cloud
  /// Functions are not deployed, or the order is older than them) or could
  /// not be read.
  final OrderPriceAudit ? priceAudit;

  const AdminOrderEntity({
    required this.orderId,
    required this.userId,
    required this.code,
    required this.stage,
    required this.hasStoredStatus,
    required this.createdDate,
    required this.createdAt,
    required this.shippingAddress,
    required this.itemCount,
    required this.recordedTotal,
    required this.products,
    required this.timeline,
    this.shippingFee = OrderFees.defaultShippingFee,
    this.codCharge = OrderFees.defaultCodCharge,
    this.updatedAt,
    this.cancelReason,
    this.customerName,
    this.customerEmail,
    this.priceAudit,
  });

  /// Items subtotal as recorded plus the stored shipping fee and COD charge.
  double get grandTotal => recordedTotal + shippingFee + codCharge;

  /// Sum of the line totals stored with the order items.
  double get itemsSubtotal => products.fold(0, (sum, item) => sum + item.totalPrice);

  /// True when the recorded total does not match the items, which can mean
  /// the order document was tampered with.
  bool get totalMismatch => (recordedTotal - itemsSubtotal).abs() > 0.009;

  int get unitCount => products.fold(0, (sum, item) => sum + item.productQuantity);

  AdminOrderEntity copyWith({
    String ? code,
    OrderStage ? stage,
    bool ? hasStoredStatus,
    DateTime ? updatedAt,
    List<OrderStatusEntity> ? timeline,
    String ? cancelReason,
    String ? customerName,
    String ? customerEmail,
    OrderPriceAudit ? priceAudit,
  }) {
    return AdminOrderEntity(
      orderId: orderId,
      userId: userId,
      code: code ?? this.code,
      stage: stage ?? this.stage,
      hasStoredStatus: hasStoredStatus ?? this.hasStoredStatus,
      createdDate: createdDate,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      shippingAddress: shippingAddress,
      itemCount: itemCount,
      recordedTotal: recordedTotal,
      shippingFee: shippingFee,
      codCharge: codCharge,
      products: products,
      timeline: timeline ?? this.timeline,
      cancelReason: cancelReason ?? this.cancelReason,
      customerName: customerName ?? this.customerName,
      customerEmail: customerEmail ?? this.customerEmail,
      priceAudit: priceAudit ?? this.priceAudit,
    );
  }
}

/// The server's re-pricing of an order against the catalog. The
/// onOrderCreated Cloud Function writes it once, when the order is created,
/// to the admin-only `OrderAudits` collection
/// (functions/src/lib/pricing.ts).
class OrderPriceAudit {
  /// True when every item was priced from the catalog, every line total and
  /// the order total matched, and nothing else was found.
  final bool matches;

  /// Sum of catalog price x quantity over the items; null when some item
  /// could not be priced.
  final double ? expectedSubtotal;

  /// What the check found; empty when [matches].
  final List<OrderPriceIssue> issues;

  /// When the check ran (server time).
  final DateTime ? checkedAt;

  const OrderPriceAudit({
    required this.matches,
    this.expectedSubtotal,
    this.issues = const [],
    this.checkedAt,
  });
}

/// One finding of an [OrderPriceAudit] (`PricingIssue` in
/// functions/src/lib/pricing.ts).
class OrderPriceIssue {
  /// The check's code, e.g. `line-total-mismatch`, `subtotal-mismatch`,
  /// `product-missing` or `product-archived`.
  final String type;

  /// Index of the item in [AdminOrderEntity.products]; null for findings
  /// about the whole order.
  final int ? line;
  final String ? productId;

  /// What the catalog gives and what the order records (amounts, or the item
  /// count for `item-count-mismatch`).
  final double ? expected;
  final double ? recorded;

  /// Technical detail, e.g. why a product could not be read.
  final String ? message;

  const OrderPriceIssue({
    required this.type,
    this.line,
    this.productId,
    this.expected,
    this.recorded,
    this.message,
  });
}
