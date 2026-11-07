import 'package:babli_fashion/data/business/repository/checkout_repository_impl.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/domain/order/entities/checkout_quote.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';
import 'package:babli_fashion/domain/order/repository/order.dart';
import 'package:babli_fashion/presentation/cart/pages/cart.dart';
import 'package:babli_fashion/presentation/cart/pages/checkout.dart';
import 'package:babli_fashion/presentation/cart/pages/order_placed.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

Map<String, dynamic> _cod({bool allowed = true, bool enabled = true, num extra = 0, num ? max}) => {
  'providerId': 'cod', 'allowed': allowed, 'enabled': enabled, 'status': enabled ? 'on' : 'off',
  'settings': {'extraCharge': extra, 'maxOrderValue': max},
};

/// Records the orders checkout places.
/// The first quote fails (offline), the next ones work.
class _FlakyCheckoutRepository extends FakeCheckoutRepository {
  int calls = 0;

  @override
  Future<CheckoutQuote> getQuote(double subtotal) async {
    if (calls++ == 0) throw Exception('offline');
    return super.getQuote(subtotal);
  }
}

class _RecordingOrderRepository extends FakeOrderRepository {
  final List<OrderRegistrationReq> placed = [];

  @override
  Future<Either> orderRegistration(OrderRegistrationReq order) async {
    placed.add(order);
    return const Right('Order registered successfully');
  }
}

void main() {
  group('CheckoutQuote', () {
    test('fees and total follow the store settings and the COD charge', () {
      var quote = CheckoutQuote.fromDocuments(500,
        storeSettings: {'shippingFee': 49, 'freeShippingAbove': null}, cod: _cod(extra: 25));
      expect(quote.fees.shippingFee, 49);
      expect(quote.fees.codCharge, 25);
      expect(quote.total, 574);
      expect(quote.canPlaceOrder, isTrue);
      expect(quote.freeShippingNote, isNull);
    });

    test('free shipping from the threshold, with a note either way', () {
      var settings = {'shippingFee': 60, 'freeShippingAbove': 1000};
      var below = CheckoutQuote.fromDocuments(800, storeSettings: settings, cod: _cod());
      expect(below.fees.shippingFee, 60);
      expect(below.freeShippingNote, 'Add ₹200 more for free shipping');
      var above = CheckoutQuote.fromDocuments(1000, storeSettings: settings, cod: _cod());
      expect(above.fees.shippingFee, 0);
      expect(above.freeShippingNote, startsWith('Free shipping applied'));
    });

    test('COD off, missing or not allowed: the store is not accepting orders', () {
      for (var cod in [_cod(enabled: false), _cod(allowed: false), null]) {
        var quote = CheckoutQuote.fromDocuments(500, cod: cod);
        expect(quote.canPlaceOrder, isFalse);
        expect(quote.blockedReason, 'This store is not accepting orders right now');
      }
    });

    test('above the COD limit the order is refused with the limit', () {
      var quote = CheckoutQuote.fromDocuments(5001, cod: _cod(max: 5000));
      expect(quote.blockedReason, 'Cash on Delivery is available up to ₹5,000');
      expect(CheckoutQuote.fromDocuments(5000, cod: _cod(max: 5000)).canPlaceOrder, isTrue);
    });

    test('an unreadable fee document blocks the order instead of using default fees', () {
      for (var quote in [
        CheckoutQuote.fromDocuments(500, codKnown: false, storeSettings: {'shippingFee': 0}),
        CheckoutQuote.fromDocuments(500, storeKnown: false, cod: _cod(extra: 40)),
      ]) {
        expect(quote.feesKnown, isFalse);
        expect(quote.canPlaceOrder, isFalse);
        expect(quote.blockedReason, CheckoutQuote.feesUnavailable);
      }
      // Missing (read, but absent) settings still mean the default fee.
      var missing = CheckoutQuote.fromDocuments(500, cod: _cod());
      expect(missing.feesKnown, isTrue);
      expect(missing.fees.shippingFee, OrderFees.defaultShippingFee);
    });
  });

  group('CheckoutRepositoryImpl', () {
    test('reads Settings/store and Integrations/cod', () async {
      var db = FakeFirebaseFirestore();
      await db.doc('Businesses/babli/Settings/store').set({'shippingFee': 40, 'freeShippingAbove': 2000});
      await db.doc('Businesses/babli/Integrations/cod').set(_cod(extra: 10, max: 3000));
      var quote = await CheckoutRepositoryImpl(firestore: db).getQuote(1200);
      expect(quote.fees.shippingFee, 40);
      expect(quote.fees.codCharge, 10);
      expect(quote.maxOrderValue, 3000);
      expect(quote.freeShippingAbove, 2000);
      expect(quote.total, 1250);
    });

    test('a store without the COD document does not accept orders', () async {
      var quote = await CheckoutRepositoryImpl(firestore: FakeFirebaseFirestore()).getQuote(100);
      expect(quote.codEnabled, isFalse);
    });
  });

  test('the order stores the fees checkout showed, even if the settings changed since', () async {
    var db = FakeFirebaseFirestore();
    await db.doc('Businesses/babli/Settings/store').set({'shippingFee': 80});
    var service = OrderFirebaseServiceImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1', email: 'u1@babli.test')),
    );
    var products = SampleData.cart;
    var subtotal = products.fold(0.0, (total, item) => total + item.totalPrice);
    var result = await service.orderRegistration(OrderRegistrationReq(
      products: products,
      createdDate: DateTime(2026, 11, 6).toString(),
      itemCount: products.length,
      totalPrice: subtotal,
      shippingAddress: '12 MG Road',
      fees: const OrderFees(shippingFee: 49, codCharge: 15),
    ));
    expect(result.isRight(), isTrue, reason: '$result');
    var order = (await db.collection('Businesses/babli/Orders').get()).docs.single.data();
    expect(order['shippingFee'], 49);
    expect(order['codCharge'], 15);
  });

test('an order without shown fees is refused when they cannot be read', () async {
    var db = FakeFirebaseFirestore(securityRules: '''
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /{document=**} {
      allow read, write: if false;
    }
  }
}
''');
    var service = OrderFirebaseServiceImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1', email: 'u1@babli.test')),
    );
    var products = SampleData.cart;
    var result = await service.orderRegistration(OrderRegistrationReq(
      products: products,
      createdDate: DateTime(2026, 11, 6).toString(),
      itemCount: products.length,
      totalPrice: 100,
      shippingAddress: '12 MG Road',
    ));
    expect(result.fold((l) => l, (r) => null), FeesUnavailable.message);
  });

  group('screens', () {
    setUpScreenTests();

    List<ProductOrderedEntity> cart() => SampleData.cart;
    double subtotal() => cart().fold(0.0, (total, item) => total + item.totalPrice);

    testWidgets('checkout shows Cash on Delivery and places the order with the shown fees', (tester) async {
      await setUpFakeDependencies();
      var orders = _RecordingOrderRepository();
      sl.registerSingleton<OrderRepository>(orders);
      (sl<CheckoutRepository>() as FakeCheckoutRepository)
        ..storeSettings = {'shippingFee': 49, 'freeShippingAbove': null}
        ..cod = _cod(extra: 25);
      await pumpScreen(tester, CheckOutPage(products: cart()), mode: ThemeMode.light, name: 'checkout/cod');

      expect(find.text('Cash on Delivery'), findsOneWidget);
      expect(find.textContaining('₹25 COD charge'), findsOneWidget);
      var expected = const OrderFees(shippingFee: 49, codCharge: 25).grandTotal(subtotal());
      expect(tester.widget<Text>(find.byKey(const ValueKey('checkout-shipping'))).data, '₹49');
      expect(tester.widget<Text>(find.byKey(const ValueKey('checkout-cod-charge'))).data, '₹25');
      var total = tester.widget<Text>(find.byKey(const ValueKey('checkout-total'))).data;
      expect(find.text(total!), findsNWidgets(2), reason: 'summary and Place Order show the same total');

      await tester.tap(find.text('Place Order'));
      await settle(tester);
      var placed = orders.placed.single;
      expect(placed.fees!.shippingFee, 49);
      expect(placed.fees!.codCharge, 25);
      expect(placed.fees!.grandTotal(placed.totalPrice), expected);
      expect(find.byType(OrderPlacedPage), findsOneWidget);
    });

    testWidgets('free shipping shows as free with a note', (tester) async {
      await setUpFakeDependencies();
      (sl<CheckoutRepository>() as FakeCheckoutRepository).storeSettings = {'shippingFee': 99, 'freeShippingAbove': 1};
      await pumpScreen(tester, CheckOutPage(products: cart()), mode: ThemeMode.dark, name: 'checkout/free_shipping');
      expect(tester.widget<Text>(find.byKey(const ValueKey('checkout-shipping'))).data, 'Free');
      expect(find.textContaining('Free shipping applied'), findsOneWidget);
      expect(find.text('₹99'), findsNothing);
    });

    testWidgets('COD switched off disables Place Order with a clear message', (tester) async {
      await setUpFakeDependencies();
      var orders = _RecordingOrderRepository();
      sl.registerSingleton<OrderRepository>(orders);
      (sl<CheckoutRepository>() as FakeCheckoutRepository).cod = _cod(enabled: false);
      await pumpScreen(tester, CheckOutPage(products: cart()), mode: ThemeMode.light, name: 'checkout/cod_off');

      expect(find.text('This store is not accepting orders right now'), findsOneWidget);
      var button = tester.widget<ElevatedButton>(find.byKey(const ValueKey('place-order-disabled')));
      expect(button.onPressed, isNull);
      await tester.tap(find.text('Place Order'));
      await settle(tester);
      expect(orders.placed, isEmpty);
    });

    testWidgets('unreadable fees disable Place Order until Retry loads them', (tester) async {
      await setUpFakeDependencies();
      var checkout = _FlakyCheckoutRepository();
      sl.registerSingleton<CheckoutRepository>(checkout);
      await pumpScreen(tester, CheckOutPage(products: cart()), mode: ThemeMode.light, name: 'checkout/fees_unavailable');
      expect(find.text(CheckoutQuote.feesUnavailable), findsOneWidget);
      expect(find.byKey(const ValueKey('place-order-disabled')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('checkout-retry-fees')));
      await settle(tester);
      expect(find.text(CheckoutQuote.feesUnavailable), findsNothing);
      expect(find.byKey(const ValueKey('place-order-disabled')), findsNothing);
    });

    testWidgets('above the COD limit Place Order is disabled with the limit', (tester) async {
      await setUpFakeDependencies();
      (sl<CheckoutRepository>() as FakeCheckoutRepository).cod = _cod(max: 1);
      await pumpScreen(tester, CheckOutPage(products: cart()), mode: ThemeMode.light, name: 'checkout/cod_limit');
      expect(find.text('Cash on Delivery is available up to ₹1'), findsOneWidget);
      expect(find.byKey(const ValueKey('place-order-disabled')), findsOneWidget);
    });

    testWidgets('the cart shows the store shipping fee, not a constant', (tester) async {
      await setUpFakeDependencies();
      (sl<CheckoutRepository>() as FakeCheckoutRepository).storeSettings = {'shippingFee': 35};
      await pumpScreen(tester, const CartPage(), mode: ThemeMode.light, name: 'checkout/cart_fee');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cart-shipping'))).data, '₹35');
      expect(find.text('₹99'), findsNothing);
    });
  });
}
