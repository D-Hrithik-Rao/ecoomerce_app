import 'package:babli_fashion/data/admin/models/admin_order_model.dart';
import 'package:babli_fashion/data/admin/models/dashboard_summary.dart';
import 'package:babli_fashion/data/admin/repository/admin_dashboard_repository_impl.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

void main() {
  group('getDashboardStats', () {
    late FakeFirebaseFirestore firestore;

    Future<void> addOrder(String uid, String id, DateTime created, double total, [String ? status]) {
      return firestore.collection('Businesses/babli/Orders').doc(id).set(checkoutOrder(
        createdDate: created,
        lineTotal: total,
        extra: {'userId': uid, if (status != null) 'status': status},
      ));
    }

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      var users = firestore.collection('Businesses/babli/Users');
      await users.doc('u1').set({'firstName': 'Zoe', 'lastName': 'Adams', 'email': 'zoe@example.com', 'userId': 'u1'});
      await users.doc('u2').set({'firstName': 'Amit', 'lastName': 'Shah', 'email': 'amit@example.com', 'userId': 'u2'});
      await users.doc('u3').set({'userId': 'u3', 'accountStatus': 'deleted'});

      var products = firestore.collection('Businesses/babli/Products');
      Future<void> addProduct(String id, int day, Map<String, dynamic> extra) {
        return products.doc(id).set(productDoc(id, created: DateTime(2026, 10, day), extra: extra));
      }
      await addProduct('p1', 1, {});                                  // stock not tracked
      await addProduct('p2', 2, {'stock': 3});                        // low
      await addProduct('p3', 3, {'stock': 0});                        // low and out
      await addProduct('p4', 4, {'stock': 0, 'archived': true});      // archived: ignored
      await addProduct('p5', 5, {'stock': null, 'archived': true});
      await addProduct('p6', 6, {'stock': 10});
      await addProduct('p7', 7, {'stock': 5});                        // at the threshold

      await addOrder('u1', 'o-placed', DateTime(2026, 10, 1), 100);
      await addOrder('u1', 'o-confirmed', DateTime(2026, 10, 2), 200, 'confirmed');
      await addOrder('u2', 'o-shipped', DateTime(2026, 10, 3), 300, 'shipped');
      await addOrder('u2', 'o-delivered1', DateTime(2026, 10, 4), 400, 'delivered');
      await addOrder('u3', 'o-cancelled', DateTime(2026, 10, 5), 500, 'cancelled');
      await addOrder('u1', 'o-delivered2', DateTime(2026, 10, 6), 50, 'delivered');

      // Legacy root orders and other businesses' orders are not counted.
      await firestore.collection('Users/u1/Orders').doc('legacy').set(checkoutOrder(createdDate: DateTime(2026, 10, 9)));
      await firestore.collection('Businesses/acme/Orders').doc('other')
        .set(checkoutOrder(createdDate: DateTime(2026, 10, 9), extra: {'userId': 'u1', 'status': 'delivered'}));
      await firestore.collection('Users').doc('legacy-user').set({'userId': 'legacy-user'});
    });

    test('computes every metric from the live collections', () async {
      var repository = AdminDashboardRepositoryImpl(firestore: firestore);
      var startedAt = DateTime.now();

      var stats = valueOf(await repository.getDashboardStats());

      // The tombstone of a deleted account is not a user.
      expect(stats.totalUsers, 2);
      expect(stats.totalProducts, 7);
      expect(stats.archivedProducts, 2);
      expect(stats.lowStockProducts, 3);
      expect(stats.outOfStockProducts, 1);
      expect(stats.recentProducts.map((product) => product.productId), ['p7', 'p6', 'p5', 'p4', 'p3']);

      expect(stats.totalOrders, 6);
      expect(stats.ordersByStage, {
        OrderStage.placed: 1,
        OrderStage.confirmed: 1,
        OrderStage.shipped: 1,
        OrderStage.delivered: 2,
        OrderStage.cancelled: 1,
      });
      expect(stats.pendingOrders, 3);
      expect(stats.completedOrders, 2);
      expect(stats.cancelledOrders, 1);
      expect(stats.openOrderValue, 600);
      expect(stats.deliveredOrderValue, 450);

      expect(stats.recentOrders.map((order) => order.orderId),
        ['o-delivered2', 'o-cancelled', 'o-delivered1', 'o-shipped', 'o-confirmed']);
      expect(stats.recentOrders[0].customerName, 'Zoe Adams');
      expect(stats.recentOrders[1].customerName, isNull);
      expect(stats.recentOrders[2].customerName, 'Amit Shah');

      expect(stats.generatedAt.isBefore(startedAt), isFalse);
    });

    test('orders without a valid status take their stage from the timeline, like the Orders list', () async {
      Map<String, dynamic> step(String title, bool done) =>
        {'title': title, 'done': done, 'createdDate': Timestamp.fromDate(DateTime(2026, 10, 8))};
      // A migrated order advanced to Delivered before checkout stamped status.
      await firestore.collection('Businesses/babli/Orders').doc('o-legacy').set(checkoutOrder(
        createdDate: DateTime(2026, 10, 7),
        lineTotal: 1000,
        extra: {'userId': 'u1', 'orderStatus': [
          step('Order Placed', true), step('Order Confirmed', true), step('Shipped', true), step('Delivered', true),
        ]},
      ));
      // A legacy status value.
      await addOrder('u2', 'o-processing', DateTime(2026, 10, 8), 70, 'processing');

      var stats = valueOf(await AdminDashboardRepositoryImpl(firestore: firestore).getDashboardStats());
      expect(stats.totalOrders, 8);
      expect(stats.ordersByStage[OrderStage.delivered], 3);
      expect(stats.deliveredOrderValue, 1450);
      expect(stats.ordersByStage[OrderStage.placed], 2, reason: 'o-placed and o-processing (no timeline)');
      expect(stats.openOrderValue, 670);
      expect(stats.recentOrders.first.orderId, 'o-processing');
    });

    test('all orders stamped: the aggregates alone decide', () async {
      await firestore.doc('Businesses/babli/Orders/o-placed').update({'status': 'placed'});
      var stats = valueOf(await AdminDashboardRepositoryImpl(firestore: firestore).getDashboardStats());
      expect(stats.ordersByStage[OrderStage.placed], 1);
      expect(stats.openOrderValue, 600);
    });

    test('works on an empty project', () async {
      var stats = valueOf(await AdminDashboardRepositoryImpl(firestore: FakeFirebaseFirestore()).getDashboardStats());

      expect(stats.totalUsers, 0);
      expect(stats.totalProducts, 0);
      expect(stats.totalOrders, 0);
      expect(stats.ordersByStage.values.every((value) => value == 0), isTrue);
      expect(stats.recentOrders, isEmpty);
      expect(stats.recentProducts, isEmpty);
      expect(stats.openOrderValue, 0);
    });
  });

  group('DashboardOrderSummary', () {
    test('counts stages, sums values and keeps the newest orders', () {
      Map<String, dynamic> order(DateTime ? created, double total, [String ? status]) {
        var data = checkoutOrder(createdDate: created ?? DateTime(2026), lineTotal: total);
        if (created == null) data['createdDate'] = '';
        if (status != null) data['status'] = status;
        return data;
      }

      var orders = [
        AdminOrderModel.fromMap(userId: 'u1', orderId: 'a', data: order(DateTime(2026, 1, 1), 10)),
        AdminOrderModel.fromMap(userId: 'u1', orderId: 'b', data: order(null, 20, 'confirmed')),
        AdminOrderModel.fromMap(userId: 'u2', orderId: 'c', data: order(DateTime(2026, 3, 1), 30, 'delivered')),
        AdminOrderModel.fromMap(userId: 'u2', orderId: 'd', data: order(DateTime(2026, 2, 1), 40, 'cancelled')),
        AdminOrderModel.fromMap(userId: 'u3', orderId: 'e', data: {
          ...order(DateTime(2026, 4, 1), 50),
          // Legacy timeline without a status field.
          'orderStatus': [
            {'title': 'Order Placed', 'done': true, 'createdDate': Timestamp.fromDate(DateTime(2026, 4, 1))},
            {'title': 'Shipped', 'done': true, 'createdDate': Timestamp.fromDate(DateTime(2026, 4, 2))},
          ],
        }),
      ];

      var summary = DashboardOrderSummary.fromOrders(orders, recentCount: 3);

      expect(summary.totalOrders, 5);
      expect(summary.ordersByStage, {
        OrderStage.placed: 1,
        OrderStage.confirmed: 1,
        OrderStage.shipped: 1,
        OrderStage.delivered: 1,
        OrderStage.cancelled: 1,
      });
      expect(summary.openOrderValue, 80);
      expect(summary.deliveredOrderValue, 30);
      expect(summary.recentOrders.map((entry) => entry.orderId), ['e', 'c', 'd']);

      var all = DashboardOrderSummary.fromOrders(orders, recentCount: 10);
      // Orders without a readable date go last.
      expect(all.recentOrders.map((entry) => entry.orderId), ['e', 'c', 'd', 'a', 'b']);
    });
  });

  group('StockSummary', () {
    test('counts tracked stock of active products only', () {
      var summary = StockSummary.fromProducts([
        {'stock': 5},
        {'stock': 6},
        {'stock': 0},
        {'stock': -2},
        {'stock': 1.0},
        {'stock': null},
        {},
        {'stock': '3'},
        {'stock': 0, 'archived': true},
        {'stock': 2, 'archived': false},
      ], threshold: 5);

      expect(summary.lowStock, 5);
      expect(summary.outOfStock, 2);
    });
  });
}
