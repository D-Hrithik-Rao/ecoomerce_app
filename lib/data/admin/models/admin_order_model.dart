import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/data/order/models/order.dart';
import 'package:babli_fashion/data/order/models/order_status.dart';
import 'package:babli_fashion/data/order/models/product_ordered.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Location of a customer order document: `Users/{userId}/Orders/{orderId}`.
class AdminOrderPath {
  final String userId;
  final String orderId;

  const AdminOrderPath({required this.userId, required this.orderId});

  /// Null for any other path, e.g. an `Orders` collection elsewhere that a
  /// collection-group query also returns.
  static AdminOrderPath ? parse(String path) {
    var segments = path.split('/');
    if (segments.length != 4) return null;
    if (segments[0] != FirestorePaths.usersId || segments[2] != FirestorePaths.ordersId) return null;
    if (segments[1].isEmpty || segments[3].isEmpty) return null;
    return AdminOrderPath(userId: segments[1], orderId: segments[3]);
  }
}

/// Reads order documents into [AdminOrderEntity]. Products, totals, the
/// code fallback and the timeline fallback come from the customer
/// [OrderModel], so admins see exactly what the customer's My Orders shows.
class AdminOrderModel {

  static AdminOrderEntity fromMap({
    required String userId,
    required String orderId,
    required Map<String, dynamic> data,
  }) {
    var normalized = <String, dynamic>{...data, 'orderId': orderId};
    var rawCreated = data['createdDate'];
    if (rawCreated is Timestamp) {
      // Checkout writes a String; tolerate a Timestamp written elsewhere.
      normalized['createdDate'] = rawCreated.toDate().toString();
    }
    var order = OrderModel.fromMap(normalized);
    var timeline = order.orderStatus.map((e) => e.toEntity()).toList();
    var updatedAt = data['updatedAt'];
    var cancelReason = data['cancelReason'];

    return AdminOrderEntity(
      orderId: orderId,
      userId: userId,
      code: order.code,
      stage: OrderStageFlow.resolve(status: data['status'], timeline: timeline),
      hasStoredStatus: OrderStage.tryParse(data['status']) != null,
      createdDate: order.createdDate,
      createdAt: createdAtOf(data, order.createdDate),
      updatedAt: updatedAt is Timestamp ? updatedAt.toDate() : null,
      shippingAddress: order.shippingAddress,
      itemCount: order.itemCount,
      recordedTotal: order.totalPrice,
      products: order.products.map((e) => e.toEntity()).toList(),
      timeline: timeline,
      cancelReason: cancelReason is String && cancelReason.trim().isNotEmpty ? cancelReason : null,
    );
  }

  /// Order date from the checkout `createdDate` string, falling back to the
  /// `createdAt` Timestamp the optional backend trigger adds.
  static DateTime ? createdAtOf(Map<String, dynamic> data, String createdDate) {
    var parsed = OrderStageFlow.parseCreatedDate(createdDate);
    if (parsed != null) return parsed;
    var createdAt = data['createdAt'];
    return createdAt is Timestamp ? createdAt.toDate() : null;
  }

  /// Newest first; orders without a readable date go last.
  static int compareNewestFirst(AdminOrderEntity a, AdminOrderEntity b) {
    var aDate = a.createdAt;
    var bDate = b.createdAt;
    if (aDate != null && bDate != null) {
      var byDate = bDate.compareTo(aDate);
      if (byDate != 0) return byDate;
    } else if (aDate != null) {
      return -1;
    } else if (bDate != null) {
      return 1;
    }
    var byUser = a.userId.compareTo(b.userId);
    return byUser != 0 ? byUser : a.orderId.compareTo(b.orderId);
  }

  /// Adds the owner's name and email. Orders of deleted customers (tombstone
  /// or missing profile, i.e. absent from [customers]) keep null values.
  static List<AdminOrderEntity> withCustomers(
    Iterable<AdminOrderEntity> orders,
    Map<String, AdminUserEntity> customers,
  ) {
    return orders.map((order) {
      var customer = customers[order.userId];
      if (customer == null) return order;
      return order.copyWith(
        customerName: customer.fullName,
        customerEmail: customer.email.isEmpty ? null : customer.email,
      );
    }).toList();
  }
}

/// Reads the price checks the onOrderCreated Cloud Function writes to
/// `OrderAudits/{orderId}` (functions/src/triggers/onOrderCreated.ts):
/// `userId`, `orderId`, `orderPath`, `recordedTotal`, `expectedSubtotal`,
/// `matches`, `issues` (`type`, optional `line`, `productId`, `expected`,
/// `recorded`, `message`), `lineCount` and `checkedAt`. Parsing never
/// throws: values with an unexpected type are left out.
class AdminPriceAuditModel {
  static const collection = FirestorePaths.orderAuditsId;

  /// Document the function uses instead of `OrderAudits/{orderId}` when that
  /// one already holds the check of another order with the same id (an order
  /// of another customer).
  static String fallbackId({required String userId, required String orderId}) => '${orderId}_$userId';

  /// False when [data] is the check of a different order: its `orderPath`
  /// (or, without one, its `userId` or `orderId`) names another order.
  /// [expectedPath] is the order's document path (default: the legacy
  /// `Users/{userId}/Orders/{orderId}`).
  static bool isFor(
    Map<String, dynamic> data, {
    required String userId,
    required String orderId,
    String ? expectedPath,
  }) {
    var orderPath = data['orderPath'];
    if (orderPath is String) {
      return orderPath == (expectedPath ?? '${FirestorePaths.usersId}/$userId/${FirestorePaths.ordersId}/$orderId');
    }
    var owner = data['userId'];
    var id = data['orderId'];
    return (owner is! String || owner == userId) && (id is! String || id == orderId);
  }

  /// The check stored in [data], or null when it has no boolean `matches`
  /// (nothing reliable to report).
  static OrderPriceAudit ? fromMap(Map<String, dynamic> data) {
    var matches = data['matches'];
    if (matches is! bool) return null;
    var rawIssues = data['issues'];
    var issues = <OrderPriceIssue>[
      if (rawIssues is List)
        for (var issue in rawIssues)
          if (issue is Map) _issueFrom(issue),
    ];
    var checkedAt = data['checkedAt'];
    return OrderPriceAudit(
      // The function sets matches only when there are no issues; a document
      // that disagrees is reported with its issues.
      matches: matches && issues.isEmpty,
      expectedSubtotal: _amount(data['expectedSubtotal']),
      issues: issues,
      checkedAt: checkedAt is Timestamp ? checkedAt.toDate() : null,
    );
  }

  static OrderPriceIssue _issueFrom(Map<dynamic, dynamic> data) {
    var line = data['line'];
    return OrderPriceIssue(
      type: _text(data['type']) ?? 'unknown',
      line: line is num && line.isFinite && line >= 0 ? line.toInt() : null,
      productId: _text(data['productId']),
      expected: _amount(data['expected']),
      recorded: _amount(data['recorded']),
      message: _text(data['message']),
    );
  }

  static double ? _amount(Object ? value) {
    return value is num && value.isFinite ? value.toDouble() : null;
  }

  static String ? _text(Object ? value) {
    if (value is! String) return null;
    var text = value.trim();
    return text.isEmpty ? null : text;
  }
}
