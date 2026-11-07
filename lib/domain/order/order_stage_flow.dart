import 'package:cloud_firestore/cloud_firestore.dart';

import 'entities/order_stage.dart';
import 'entities/order_status.dart';

/// Order status business rules shared by the customer order screens and the
/// admin dashboard. `firestore.rules` and the Cloud Functions enforce the same
/// transitions, so keep them in sync.
class OrderStageFlow {

  /// Fulfilment steps in order. [OrderStage.cancelled] is a terminal branch.
  static const steps = [
    OrderStage.placed,
    OrderStage.confirmed,
    OrderStage.shipped,
    OrderStage.delivered,
  ];

  static const Map<OrderStage, List<OrderStage>> _transitions = {
    OrderStage.placed: [OrderStage.confirmed, OrderStage.cancelled],
    OrderStage.confirmed: [OrderStage.shipped, OrderStage.cancelled],
    OrderStage.shipped: [OrderStage.delivered],
    OrderStage.delivered: [],
    OrderStage.cancelled: [],
  };

  static List<OrderStage> allowedNext(OrderStage from) => _transitions[from] ?? const [];

  static bool canTransition(OrderStage from, OrderStage to) => allowedNext(from).contains(to);

  /// Maps a timeline title such as "Order Confirmed" to its stage.
  static OrderStage ? stageForTitle(String title) {
    var lower = title.toLowerCase();
    if (lower.contains('cancel')) return OrderStage.cancelled;
    if (lower.contains('deliver')) return OrderStage.delivered;
    if (lower.contains('ship')) return OrderStage.shipped;
    if (lower.contains('confirm') || lower.contains('process')) return OrderStage.confirmed;
    if (lower.contains('place')) return OrderStage.placed;
    return null;
  }

  /// Current stage of an order document: the `status` field when present,
  /// otherwise the last completed timeline step, otherwise [OrderStage.placed]
  /// (orders created by the app start without either field).
  static OrderStage resolve({Object ? status, List<OrderStatusEntity> ? timeline}) {
    var parsed = OrderStage.tryParse(status);
    if (parsed != null) return parsed;

    OrderStage ? latest;
    for (var entry in timeline ?? const <OrderStatusEntity>[]) {
      if (!entry.done) continue;
      var stage = stageForTitle(entry.title);
      if (stage == null) continue;
      if (stage == OrderStage.cancelled) return OrderStage.cancelled;
      if (latest == null || steps.indexOf(stage) > steps.indexOf(latest)) {
        latest = stage;
      }
    }
    return latest ?? OrderStage.placed;
  }

  /// Timeline shown for an order that has no `orderStatus` yet.
  static List<OrderStatusEntity> initialTimeline(Timestamp createdAt) {
    return steps.map((stage) => OrderStatusEntity(
      title: stage.title,
      done: stage == OrderStage.placed,
      createdDate: createdAt,
    )).toList();
  }

  /// Timeline after moving the order to [next]. Steps that were already
  /// reached keep their dates, newly reached steps get [now], pending steps
  /// show the order date, and a cancellation adds a completed "Cancelled" step.
  static List<OrderStatusEntity> timelineFor(
    OrderStage next, {
    required List<OrderStatusEntity> current,
    required Timestamp now,
    required Timestamp createdAt,
  }) {
    var reachedAt = <OrderStage, Timestamp>{};
    for (var entry in current) {
      var stage = stageForTitle(entry.title);
      if (stage != null && entry.done) reachedAt[stage] = entry.createdDate;
    }
    reachedAt.putIfAbsent(OrderStage.placed, () => createdAt);

    if (next == OrderStage.cancelled) {
      return [
        for (var stage in steps)
          OrderStatusEntity(
            title: stage.title,
            done: reachedAt.containsKey(stage),
            createdDate: reachedAt[stage] ?? createdAt,
          ),
        OrderStatusEntity(title: OrderStage.cancelled.title, done: true, createdDate: now),
      ];
    }

    var nextIndex = steps.indexOf(next);
    return [
      for (var i = 0; i < steps.length; i++)
        OrderStatusEntity(
          title: steps[i].title,
          done: i <= nextIndex,
          createdDate: i <= nextIndex ? (reachedAt[steps[i]] ?? now) : createdAt,
        ),
    ];
  }

  /// Short human-friendly order code: the first 8 characters of the order
  /// document id, upper-cased. Checkout stamps this value as the order's
  /// `code` (Spark mode: the client writes it, firestore.rules check it).
  static String codeFromOrderId(String ? orderId) {
    if (orderId == null || orderId.isEmpty) return 'N/A';
    return orderId.substring(0, orderId.length < 8 ? orderId.length : 8).toUpperCase();
  }

  /// Parses the `createdDate` string written at checkout
  /// (`DateTime.now().toString()`).
  static DateTime ? parseCreatedDate(String ? createdDate) {
    if (createdDate == null || createdDate.isEmpty) return null;
    return DateTime.tryParse(createdDate);
  }
}
