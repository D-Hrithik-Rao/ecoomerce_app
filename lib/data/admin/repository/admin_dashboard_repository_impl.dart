import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

import '../helpers/admin_errors.dart';
import '../models/admin_order_model.dart';
import '../models/admin_product_model.dart';
import '../models/dashboard_summary.dart';
import '../source/admin_firebase.dart';
import '../source/admin_order_source.dart';

/// Overview metrics from the live data. Counts use aggregate queries; order
/// metrics come from one collection-group read. Any failed query fails the
/// whole overview, so no number is ever made up.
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
        _orders.fetchAll(),
      ]);

      var allUsers = results[0] as int;
      var deletedUsers = results[1] as int;
      var lowStock = results[4] as QuerySnapshot<Map<String, dynamic>>;
      var recentProducts = results[5] as QuerySnapshot<Map<String, dynamic>>;
      var orders = DashboardOrderSummary.fromOrders(results[6] as List<AdminOrderEntity>);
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

  Future<int> _count(Query<Map<String, dynamic>> query) async {
    var snapshot = await query.count().get();
    var count = snapshot.count;
    if (count == null) throw StateError('Firestore returned no count.');
    return count;
  }
}
