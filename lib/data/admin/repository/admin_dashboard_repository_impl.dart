import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

import '../helpers/admin_errors.dart';
import '../models/admin_order_model.dart';
import '../models/admin_product_model.dart';
import '../models/dashboard_summary.dart';
import '../source/admin_firebase.dart';
import '../source/admin_order_source.dart';

/// Overview metrics from the live data of the business. Counts and order
/// values use aggregate queries (`count()`, `sum()`), so no order or user is
/// read in full (except orders while some have no valid `status`, see
/// [_orderSummary]); only the few recent orders and products shown on the
/// overview are fetched. Any failed query fails the whole overview, so no
/// number is ever made up.
class AdminDashboardRepositoryImpl extends AdminDashboardRepository {
  final AdminFirebase _firebase;
  final AdminOrderSource _orders;

  AdminDashboardRepositoryImpl({FirebaseFirestore ? firestore, FirestorePaths ? paths})
    : this._(AdminFirebase(firestore: firestore, paths: paths));

  AdminDashboardRepositoryImpl._(AdminFirebase firebase)
    : _firebase = firebase,
      _orders = AdminOrderSource(firebase);

  @override
  Future<Either<String, DashboardStatsEntity>> getDashboardStats() {
    return guardAdmin(() async {
      var products = _firebase.products;
      var results = await Future.wait<Object>([
        _count(_firebase.users),
        _count(_firebase.users.where('accountStatus', isEqualTo: AccountStatus.deleted.value)),
        _count(products),
        _count(products.where('archived', isEqualTo: true)),
        // Single-field range query (no composite index). Archived products
        // are excluded locally, which a count() would need an index for.
        products.where('stock', isLessThanOrEqualTo: AdminConfig.lowStockThreshold).get(),
        products.orderBy('createdDate', descending: true).limit(AdminConfig.overviewListSize).get(),
        _orderSummary(),
      ]);

      var allUsers = results[0] as int;
      var deletedUsers = results[1] as int;
      var lowStock = results[4] as QuerySnapshot<Map<String, dynamic>>;
      var recentProducts = results[5] as QuerySnapshot<Map<String, dynamic>>;
      var orders = results[6] as DashboardOrderSummary;
      var stock = StockSummary.fromProducts(lowStock.docs.map((doc) => doc.data()));

      // Names only for the few orders shown on the overview.
      var customers = await _orders.fetchCustomers(orders.recentOrders.map((order) => order.userId));

      return DashboardStatsEntity(
        // Deleted accounts leave a tombstone that is not a user any more.
        totalUsers: max(0, allUsers - deletedUsers),
        totalProducts: results[2] as int,
        archivedProducts: results[3] as int,
        totalOrders: orders.totalOrders,
        ordersByStage: orders.ordersByStage,
        openOrderValue: orders.openOrderValue,
        deliveredOrderValue: orders.deliveredOrderValue,
        recentOrders: AdminOrderModel.withCustomers(orders.recentOrders, customers),
        recentProducts: AdminProductModel.parseAll(recentProducts.docs),
        lowStockProducts: stock.lowStock,
        outOfStockProducts: stock.outOfStock,
        generatedAt: DateTime.now(),
      );
    });
  }

  /// Order counts per stage and the open and delivered values from
  /// aggregate queries on `Businesses/{bid}/Orders`, plus the newest orders.
  ///
  /// The aggregates count the stored `status`. Orders without a valid one
  /// (placed before checkout stamped it, or with a legacy value) take their
  /// stage from the timeline, like the Orders list: when any exist, the
  /// overview is computed from the full list instead, so both screens agree.
  Future<DashboardOrderSummary> _orderSummary() async {
    var orders = _firebase.orders;
    Query<Map<String, dynamic>> inStage(OrderStage stage) => orders.where('status', isEqualTo: stage.value);
    var totals = await Future.wait([
      _countAndSum(orders),
      _countAndSum(inStage(OrderStage.delivered)),
      _countAndSum(inStage(OrderStage.cancelled)),
      _countAndSum(inStage(OrderStage.placed), withSum: false),
      _countAndSum(inStage(OrderStage.confirmed), withSum: false),
      _countAndSum(inStage(OrderStage.shipped), withSum: false),
    ]);
    var all = totals[0];
    var delivered = totals[1];
    var cancelled = totals[2];
    var placed = totals[3];
    var confirmed = totals[4];
    var shipped = totals[5];

    var stamped = placed.count + confirmed.count + shipped.count + delivered.count + cancelled.count;
    if (stamped != all.count) {
      return DashboardOrderSummary.fromOrders(await _orders.fetchAll());
    }

    // createdDate is the checkout's `DateTime.toString()`, which sorts by
    // time; every order has it (createdAt is missing on older orders).
    var recent = await orders.orderBy('createdDate', descending: true).limit(AdminConfig.overviewListSize).get();
    var recentOrders = AdminOrderSource.parseDocuments(recent.docs);

    return DashboardOrderSummary(
      totalOrders: all.count,
      ordersByStage: {
        OrderStage.placed: placed.count,
        OrderStage.confirmed: confirmed.count,
        OrderStage.shipped: shipped.count,
        OrderStage.delivered: delivered.count,
        OrderStage.cancelled: cancelled.count,
      },
      openOrderValue: max(0, all.sum - delivered.sum - cancelled.sum),
      deliveredOrderValue: delivered.sum,
      recentOrders: recentOrders,
    );
  }

  Future<({int count, double sum})> _countAndSum(Query<Map<String, dynamic>> query, {bool withSum = true}) async {
    if (!withSum) return (count: await _count(query), sum: 0.0);
    var snapshot = await query.aggregate(count(), sum('totalPrice')).get();
    var total = snapshot.count;
    if (total == null) throw StateError('Firestore returned no count.');
    return (count: total, sum: snapshot.getSum('totalPrice') ?? 0.0);
  }

  Future<int> _count(Query<Map<String, dynamic>> query) async {
    var snapshot = await query.count().get();
    var count = snapshot.count;
    if (count == null) throw StateError('Firestore returned no count.');
    return count;
  }
}
