import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';

import 'admin_order_model.dart';

/// Order metrics of the overview. The dashboard builds it from aggregate
/// queries; [DashboardOrderSummary.fromOrders] computes the same from a list.
class DashboardOrderSummary {
  final int totalOrders;

  /// Count for every [OrderStage] (0 when none).
  final Map<OrderStage, int> ordersByStage;

  /// Sums of the recorded totals (items subtotal written by the customer
  /// app, shipping excluded) of open and of delivered orders.
  final double openOrderValue;
  final double deliveredOrderValue;

  /// Newest orders first, at most the requested number.
  final List<AdminOrderEntity> recentOrders;

  const DashboardOrderSummary({
    required this.totalOrders,
    required this.ordersByStage,
    required this.openOrderValue,
    required this.deliveredOrderValue,
    required this.recentOrders,
  });

  factory DashboardOrderSummary.fromOrders(
    List<AdminOrderEntity> orders, {
    int recentCount = AdminConfig.overviewListSize,
  }) {
    var byStage = {for (var stage in OrderStage.values) stage: 0};
    var openValue = 0.0;
    var deliveredValue = 0.0;
    for (var order in orders) {
      byStage[order.stage] = (byStage[order.stage] ?? 0) + 1;
      if (order.stage.isOpen) openValue += order.recordedTotal;
      if (order.stage == OrderStage.delivered) deliveredValue += order.recordedTotal;
    }
    var newestFirst = List.of(orders)..sort(AdminOrderModel.compareNewestFirst);
    return DashboardOrderSummary(
      totalOrders: orders.length,
      ordersByStage: byStage,
      openOrderValue: openValue,
      deliveredOrderValue: deliveredValue,
      recentOrders: newestFirst.take(recentCount).toList(),
    );
  }
}

/// Stock alerts among active (not archived) products whose stock is
/// tracked. Out-of-stock products are also counted as low stock.
class StockSummary {
  final int lowStock;
  final int outOfStock;

  const StockSummary({required this.lowStock, required this.outOfStock});

  factory StockSummary.fromProducts(
    Iterable<Map<String, dynamic>> products, {
    int threshold = AdminConfig.lowStockThreshold,
  }) {
    var low = 0;
    var out = 0;
    for (var data in products) {
      if (data['archived'] == true) continue;
      var stock = data['stock'];
      if (stock is! num) continue;
      if (stock <= threshold) low++;
      if (stock <= 0) out++;
    }
    return StockSummary(lowStock: low, outOfStock: out);
  }
}
