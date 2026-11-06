import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';

import 'admin_order_filter.dart';

abstract class AdminOrdersState {
  /// Kept in every state so a filter chosen while loading is not lost.
  final AdminOrderFilter filter;
  const AdminOrdersState({required this.filter});
}

class AdminOrdersLoading extends AdminOrdersState {
  const AdminOrdersLoading({required super.filter});
}

class AdminOrdersLoaded extends AdminOrdersState {
  /// Every order, newest first.
  final List<AdminOrderEntity> orders;

  /// The [orders] that match [filter].
  final List<AdminOrderEntity> visibleOrders;

  /// Orders matching the search and date filters, per stage (status chips).
  final Map<OrderStage, int> stageCounts;

  /// Orders matching the search and date filters, whatever their status.
  final int searchMatches;

  const AdminOrdersLoaded({
    required super.filter,
    required this.orders,
    required this.visibleOrders,
    required this.stageCounts,
    required this.searchMatches,
  });

  factory AdminOrdersLoaded.from(List<AdminOrderEntity> orders, AdminOrderFilter filter) {
    var counts = <OrderStage, int>{};
    var matches = 0;
    var visible = <AdminOrderEntity>[];
    for (var order in orders) {
      if (!filter.matchesSearchAndDate(order)) continue;
      matches++;
      counts[order.stage] = (counts[order.stage] ?? 0) + 1;
      if (filter.matchesStatus(order)) visible.add(order);
    }
    return AdminOrdersLoaded(
      filter: filter,
      orders: orders,
      visibleOrders: visible,
      stageCounts: counts,
      searchMatches: matches,
    );
  }

  int countFor(OrderStage stage) => stageCounts[stage] ?? 0;

  int get openCount => OrderStage.values
    .where((stage) => stage.isOpen)
    .fold(0, (sum, stage) => sum + countFor(stage));
}

class AdminOrdersFailure extends AdminOrdersState {
  final String errorMessage;
  const AdminOrdersFailure({required super.filter, required this.errorMessage});
}
