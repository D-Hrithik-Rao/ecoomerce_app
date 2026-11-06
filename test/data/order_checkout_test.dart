import 'package:babli_fashion/data/admin/models/admin_order_model.dart';
import 'package:babli_fashion/data/order/models/order.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checkout writes `Businesses/{bid}/Orders/{autoId}` with exactly the 14
/// keys firestore.rules accept (MULTI_BUSINESS_SPEC.md §0.1).
void main() {
  const uid = 'u1';
  const orders = 'Businesses/babli/Orders';
  const cart = 'Businesses/babli/Users/$uid/Cart';
  const expectedKeys = {
    'products', 'createdDate', 'itemCount', 'totalPrice', 'shippingAddress',
    'userId', 'businessId', 'paymentMethod', 'shippingFee', 'codCharge',
    'code', 'status', 'orderStatus', 'createdAt',
  };

  late FakeFirebaseFirestore db;
  late OrderFirebaseServiceImpl service;

  ProductOrderedEntity line(String cartId, double total) {
    return ProductOrderedEntity(
      productId: 'p-$cartId',
      productTitle: 'Tee',
      productQuantity: 1,
      productColor: 'Black',
      productSize: 'M',
      productPrice: total,
      totalPrice: total,
      productImage: '',
      createdDate: DateTime(2026, 11, 6).toString(),
      id: cartId,
    );
  }

  OrderRegistrationReq request(List<ProductOrderedEntity> products) {
    return OrderRegistrationReq(
      products: products,
      createdDate: DateTime(2026, 11, 6, 10, 30).toString(),
      itemCount: products.length,
      totalPrice: products.fold(0.0, (total, item) => total + item.totalPrice),
      shippingAddress: '12 MG Road, Pune 411001',
    );
  }

  Future<Map<String, dynamic>> placeOrder(List<ProductOrderedEntity> products) async {
    var result = await service.orderRegistration(request(products));
    expect(result.isRight(), isTrue, reason: '$result');
    var snapshot = await db.collection(orders).get();
    expect(snapshot.docs, hasLength(1));
    return {...snapshot.docs.single.data(), '_id': snapshot.docs.single.id};
  }

  setUp(() async {
    db = FakeFirebaseFirestore();
    service = OrderFirebaseServiceImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid, email: 'u1@babli.test')),
    );
    for (var id in ['c1', 'c2', 'keep']) {
      await db.doc('$cart/$id').set({'productId': 'p-$id'});
    }
  });

  group('order document', () {
    test('has exactly the 14 keys with the stamped values', () async {
      await db.doc('Businesses/babli/Settings/store').set({'shippingFee': 49, 'freeShippingAbove': null});
      await db.doc('Businesses/babli/Integrations/cod').set({
        'providerId': 'cod', 'allowed': true, 'enabled': true, 'status': 'on',
        'settings': {'extraCharge': 25, 'maxOrderValue': null},
      });

      var order = await placeOrder([line('c1', 300), line('c2', 200)]);
      var id = order.remove('_id') as String;

      expect(order.keys.toSet(), expectedKeys);
      expect(order['userId'], uid);
      expect(order['businessId'], 'babli');
      expect(order['paymentMethod'], 'cod');
      expect(order['shippingFee'], 49);
      expect(order['codCharge'], 25);
      expect(order['totalPrice'], 500);
      expect(order['itemCount'], 2);
      expect((order['products'] as List), hasLength(2));
      expect(order['code'], id.substring(0, 8).toUpperCase());
      expect(order['status'], 'placed');
      expect(order['createdAt'], isA<Timestamp>());

      var timeline = (order['orderStatus'] as List).cast<Map>();
      expect(timeline.map((step) => step['title']), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
      expect(timeline.map((step) => step['done']), [true, false, false, false]);
      for (var step in timeline) {
        expect(step.keys.toSet(), {'title', 'done', 'createdDate'});
        expect(step['createdDate'], isA<Timestamp>());
      }
    });

    test('clears exactly the ordered cart lines', () async {
      await placeOrder([line('c1', 300), line('c2', 200)]);
      var left = await db.collection(cart).get();
      expect(left.docs.map((doc) => doc.id), ['keep']);
    });

    test('falls back to shipping 99 and no COD charge when the settings are missing', () async {
      var order = await placeOrder([line('c1', 300)]);
      expect(order['shippingFee'], OrderFees.defaultShippingFee);
      expect(order['codCharge'], 0);
    });

    test('free shipping from freeShippingAbove', () async {
      await db.doc('Businesses/babli/Settings/store').set({'shippingFee': 60, 'freeShippingAbove': 500});
      var order = await placeOrder([line('c1', 300), line('c2', 200)]);
      expect(order['shippingFee'], 0);
    });

    test('orderDocument builds the same 14 keys for any id', () {
      var document = OrderFirebaseServiceImpl.orderDocument(
        request([line('c1', 100)]),
        orderId: 'abc',
        uid: uid,
        businessId: 'acme',
        fees: const OrderFees(shippingFee: 0, codCharge: 10),
        now: Timestamp.fromDate(DateTime(2026, 11, 6)),
      );
      expect(document.keys.toSet(), expectedKeys);
      expect(document['code'], 'ABC');
      expect(document['businessId'], 'acme');
      expect(document['createdAt'], FieldValue.serverTimestamp());
    });

    test('signed out: nothing is written', () async {
      var signedOut = OrderFirebaseServiceImpl(firestore: db, auth: MockFirebaseAuth());
      expect((await signedOut.orderRegistration(request([line('c1', 100)]))).isLeft(), isTrue);
      expect((await db.collection(orders).get()).docs, isEmpty);
      expect((await db.collection(cart).get()).docs, hasLength(3));
    });
  });

  group('My Orders', () {
    test("queries where('userId', '==', uid) and keeps the stored fees", () async {
      await placeOrder([line('c1', 300)]);
      await db.collection(orders).add({'userId': 'other', 'products': [], 'totalPrice': 5});

      var listed = (await service.getOrders()).getOrElse(() => []) as List;
      expect(listed, hasLength(1));
      var model = OrderModel.fromMap(Map<String, dynamic>.from(listed.single as Map)).toEntity();
      expect(model.shippingFee, 99);
      expect(model.codCharge, 0);
      expect(model.grandTotal, 399);
    });
  });

  group('grand total', () {
    Map<String, dynamic> stored({Object ? shippingFee, Object ? codCharge}) {
      return {
        'products': [],
        'createdDate': DateTime(2026, 11, 6).toString(),
        'itemCount': 0,
        'totalPrice': 1000,
        'shippingAddress': '',
        if (shippingFee != null) 'shippingFee': shippingFee,
        if (codCharge != null) 'codCharge': codCharge,
      };
    }

    test('shopper order: subtotal + stored shipping + stored COD charge', () {
      var order = OrderModel.fromMap(stored(shippingFee: 49, codCharge: 25)).toEntity();
      expect(order.shippingFee, 49);
      expect(order.codCharge, 25);
      expect(order.grandTotal, 1074);
    });

    test('shopper order without stored fees: 99 and 0', () {
      var order = OrderModel.fromMap(stored()).toEntity();
      expect(order.grandTotal, 1099);
    });

    test('free shipping (0) is kept, not replaced by the default', () {
      expect(OrderModel.fromMap(stored(shippingFee: 0, codCharge: 0)).toEntity().grandTotal, 1000);
    });

    test('admin order: same fees and grand total', () {
      var admin = AdminOrderModel.fromMap(userId: uid, orderId: 'o1', data: stored(shippingFee: 49, codCharge: 25));
      expect(admin.shippingFee, 49);
      expect(admin.codCharge, 25);
      expect(admin.grandTotal, 1074);

      var legacy = AdminOrderModel.fromMap(userId: uid, orderId: 'o2', data: stored());
      expect(legacy.shippingFee, 99);
      expect(legacy.codCharge, 0);
      expect(legacy.grandTotal, 1099);
    });

    test('invalid stored fees fall back to the defaults', () {
      var order = OrderModel.fromMap(stored(shippingFee: -5, codCharge: 'x')).toEntity();
      expect(order.grandTotal, 1099);
    });
  });

  group('OrderFees', () {
    test('shippingFor uses the store fee, free shipping and the fallback', () {
      expect(OrderFees.shippingFor(100, null), 99);
      expect(OrderFees.shippingFor(100, {}), 99);
      expect(OrderFees.shippingFor(100, {'shippingFee': 40}), 40);
      expect(OrderFees.shippingFor(100, {'shippingFee': 40, 'freeShippingAbove': 100}), 0);
      expect(OrderFees.shippingFor(99.5, {'shippingFee': 40, 'freeShippingAbove': 100}), 40);
      expect(OrderFees.shippingFor(100, {'shippingFee': 40, 'freeShippingAbove': null}), 40);
    });

    test('codChargeFrom reads settings.extraCharge', () {
      expect(OrderFees.codChargeFrom(null), 0);
      expect(OrderFees.codChargeFrom({'settings': {}}), 0);
      expect(OrderFees.codChargeFrom({'settings': {'extraCharge': 30}}), 30);
      expect(OrderFees.codChargeFrom({'settings': {'extraCharge': 200000}}), 0);
    });
  });
}
