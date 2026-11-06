import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

import 'admin_order.dart';

/// Overview metrics computed from the live Firestore data.
class DashboardStatsEntity {
  final int totalUsers;
  final int totalProducts;
  final int archivedProducts;
  final int totalOrders;
  final Map<OrderStage, int> ordersByStage;

  /// Sum of recorded order totals (items, excluding shipping) for open and
  /// delivered orders. These come from order documents written by the
  /// customer app, not from payment records.
  final double openOrderValue;
  final double deliveredOrderValue;

  final List<AdminOrderEntity> recentOrders;
  final List<ProductEntity> recentProducts;

  /// Active products whose tracked stock is at or below the low-stock
  /// threshold / at zero.
  final int lowStockProducts;
  final int outOfStockProducts;
  final DateTime generatedAt;

  const DashboardStatsEntity({
    required this.totalUsers,
    required this.totalProducts,
    required this.archivedProducts,
    required this.totalOrders,
    required this.ordersByStage,
    required this.openOrderValue,
    required this.deliveredOrderValue,
    required this.recentOrders,
    required this.recentProducts,
    required this.lowStockProducts,
    required this.outOfStockProducts,
    required this.generatedAt,
  });

  int countFor(OrderStage stage) => ordersByStage[stage] ?? 0;

  /// Orders still being fulfilled (placed, confirmed or shipped).
  int get pendingOrders => OrderStage.values
    .where((stage) => stage.isOpen)
    .fold(0, (sum, stage) => sum + countFor(stage));

  int get completedOrders => countFor(OrderStage.delivered);

  int get cancelledOrders => countFor(OrderStage.cancelled);
}
