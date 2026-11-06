import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';

/// Search and filters of the admin orders list. Filtering runs in memory on
/// the orders that are already loaded.
class AdminOrderFilter {
  final String query;

  /// Only orders in this stage; `null` for every stage.
  final OrderStage ? stage;

  /// Only orders still being fulfilled (placed, confirmed or shipped). Never
  /// set together with [stage].
  final bool openOnly;

  /// Inclusive range of order dates, as local calendar days (midnight).
  final DateTime ? from;
  final DateTime ? to;

  const AdminOrderFilter({
    this.query = '',
    this.stage,
    this.openOnly = false,
    this.from,
    this.to,
  });

  bool get hasQuery => _needle.isNotEmpty;

  bool get hasStatus => stage != null || openOnly;

  bool get hasDateRange => from != null && to != null;

  bool get isActive => hasQuery || hasStatus || hasDateRange;

  /// Lower-cased query without a leading `#`, so "#AB12" finds code AB12.
  String get _needle {
    var value = query.trim().toLowerCase();
    while (value.startsWith('#')) {
      value = value.substring(1).trimLeft();
    }
    return value;
  }

  AdminOrderFilter withQuery(String query) {
    return AdminOrderFilter(query: query, stage: stage, openOnly: openOnly, from: from, to: to);
  }

  AdminOrderFilter withStatus({OrderStage ? stage, bool openOnly = false}) {
    return AdminOrderFilter(
      query: query,
      stage: stage,
      openOnly: stage == null && openOnly,
      from: from,
      to: to,
    );
  }

  /// Passing `null` for either day clears the date filter.
  AdminOrderFilter withDateRange(DateTime ? from, DateTime ? to) {
    if (from == null || to == null) {
      return AdminOrderFilter(query: query, stage: stage, openOnly: openOnly);
    }
    var start = DateTime(from.year, from.month, from.day);
    var end = DateTime(to.year, to.month, to.day);
    if (end.isBefore(start)) {
      var swap = start;
      start = end;
      end = swap;
    }
    return AdminOrderFilter(query: query, stage: stage, openOnly: openOnly, from: start, to: end);
  }

  bool matchesStatus(AdminOrderEntity order) {
    if (stage != null) return order.stage == stage;
    if (openOnly) return order.stage.isOpen;
    return true;
  }

  /// Case-insensitive match on the order code, order id, customer name and
  /// customer email.
  bool matchesQuery(AdminOrderEntity order) {
    var needle = _needle;
    if (needle.isEmpty) return true;
    bool contains(String ? value) => value != null && value.toLowerCase().contains(needle);
    return contains(order.code) ||
      contains(order.orderId) ||
      contains(order.customerName) ||
      contains(order.customerEmail);
  }

  /// Orders without a readable date never match a date range.
  bool matchesDate(AdminOrderEntity order) {
    var start = from;
    var end = to;
    if (start == null || end == null) return true;
    var created = order.createdAt?.toLocal();
    if (created == null) return false;
    var first = DateTime(start.year, start.month, start.day);
    var afterLast = DateTime(end.year, end.month, end.day + 1);
    return !created.isBefore(first) && created.isBefore(afterLast);
  }

  /// Search and date match, whatever the status (used for the status counts).
  bool matchesSearchAndDate(AdminOrderEntity order) => matchesQuery(order) && matchesDate(order);

  bool matches(AdminOrderEntity order) => matchesSearchAndDate(order) && matchesStatus(order);

  List<AdminOrderEntity> apply(List<AdminOrderEntity> orders) => orders.where(matches).toList();
}
