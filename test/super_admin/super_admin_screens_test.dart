import 'package:babli_fashion/core/di/locator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sa_test_support.dart';

void main() {
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;

  setUp(() async {
    await sl.reset();
    db = FakeFirebaseFirestore();
    await db.doc('PlatformAdmins/sa-1').set({'active': true});
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'sa-1', email: 'boss@platform.in'));
  });

  testWidgets('Create business form validates and writes the batch', (tester) async {
    await seedBusiness(db, 'babli');
    await db.doc('Businesses/babli').update({'tenantId': ''});
    await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/new');

    // Empty tenant id while babli holds the project pool is refused.
    await enterVisible(tester, find.byKey(const ValueKey('field-bid')), 'acme');
    await enterVisible(tester, find.byKey(const ValueKey('field-name')), 'Acme Fashion');
    await enterVisible(tester, find.byKey(const ValueKey('field-color')), '#E91E63');
    await tester.pump();
    expect(find.byKey(const ValueKey('branding-preview')), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('create-business-submit')));
    await settle(tester);
    expect((await db.doc('Businesses/acme').get()).exists, isFalse);
    expect(find.textContaining('already used by babli'), findsOneWidget);

    await enterVisible(tester, find.byKey(const ValueKey('field-tenant')), 'acme-t1');
    await tapVisible(tester, find.byKey(const ValueKey('create-business-submit')));
    await settle(tester, 20);

    var biz = (await db.doc('Businesses/acme').get()).data()!;
    expect(biz['tenantId'], 'acme-t1');
    expect(biz['branding'], {'logoUrl': '', 'primaryColor': '#E91E63'});
    expect((await db.doc('Businesses/acme/Public/profile').get()).exists, isTrue);
    expect((await db.doc('Businesses/acme/Settings/store').get()).data()!['shippingFee'], 99);
    expect((await db.doc('Businesses/acme/Integrations/cod').get()).data()!['allowed'], false);
    // Navigated to the new business.
    expect(find.text('Profile & branding'), findsOneWidget);
  });

  testWidgets('AMC tab: create a period and record a payment with a receipt', (tester) async {
    await seedBusiness(db, 'acme');
    await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme?tab=amc');
    expect(find.text('No AMC period yet. Create the first period below.'), findsOneWidget);

    await tapVisible(tester, find.byKey(const ValueKey('new-period')));
    await settle(tester);
    await enterVisible(tester, find.byKey(const ValueKey('period-start')), '2026-11-15');
    await enterVisible(tester, find.byKey(const ValueKey('period-end')), '2027-11-14');
    await enterVisible(tester, find.byKey(const ValueKey('period-amount')), '12000');
    await tapVisible(tester, find.byKey(const ValueKey('period-save')));
    await settle(tester, 20);

    var periods = await db.collection('Businesses/acme/AmcPeriods').get();
    expect(periods.docs, hasLength(1));
    var periodId = periods.docs.single.id;
    expect(find.byKey(const ValueKey('renew-amc')), findsOneWidget);

    await tapVisible(tester, find.byKey(ValueKey('record-payment-$periodId')));
    await settle(tester);
    await enterVisible(tester, find.byKey(const ValueKey('payment-amount')), '2000');
    await tapVisible(tester, find.byKey(const ValueKey('payment-save')));
    await settle(tester, 20);

    var payments = await db.collection('Businesses/acme/AmcPayments').get();
    expect(payments.docs.single.data()['receiptNo'], matches(RegExp(r'^AMC/\d{2}-\d{2}/0001$')));
    expect((await db.doc('Businesses/acme/AmcPeriods/$periodId').get()).data()!['paymentStatus'], 'partial');
    expect(find.text(payments.docs.single.data()['receiptNo'] as String), findsOneWidget);
  });

  testWidgets('Shipping & payments: seed catalog, allow COD; coming-soon providers are disabled', (tester) async {
    await seedBusiness(db, 'acme');
    await db.doc('Businesses/acme/Integrations/cod').set({
      'providerId': 'cod', 'allowed': false, 'keysManagedBy': 'admin', 'enabled': false, 'settings': {}, 'status': 'off',
    });
    await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme?tab=shipping');

    await tapVisible(tester, find.byKey(const ValueKey('seed-catalog')));
    await settle(tester, 20);
    expect(find.text('Cash on Delivery'), findsOneWidget);
    expect(find.text('Coming soon'), findsNWidgets(3));
    expect(find.byKey(const ValueKey('allow-razorpay')), findsNothing);

    await tapVisible(tester, find.byKey(const ValueKey('allow-cod')));
    await settle(tester, 20);
    var cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
    expect([cod['allowed'], cod['enabled'], cod['status']], [true, false, 'off']);
  });

  testWidgets('Platform settings save branding and defaults; activity log lists actions', (tester) async {
    await pumpApp(tester, db: db, auth: auth, initialLocation: '/settings');
    await enterVisible(tester, find.byKey(const ValueKey('platform-name')), 'ShopGrid');
    await tester.pump();
    await tapVisible(tester, find.byKey(const ValueKey('save-branding')));
    await settle(tester, 20);
    expect((await db.doc('PlatformSettings/branding').get()).data()!['platformName'], 'ShopGrid');
    expect(find.textContaining('Powered by ShopGrid'), findsWidgets);

    await tester.tap(find.text('Activity').first);
    await settle(tester, 20);
    expect(find.text('platform.branding.update'), findsOneWidget);
  });

  testWidgets('dashboard renders on a phone in dark mode', (tester) async {
    await seedBusiness(db, 'acme');
    await db.doc('Businesses/acme').update({
      'amc': {'currentPeriodId': 'p', 'endDate': '2000-01-01', 'paymentStatus': 'unpaid', 'state': 'expired'},
    });
    await pumpApp(tester, db: db, auth: auth, size: const Size(390, 844), themeMode: ThemeMode.dark);
    expect(find.text('AMC expired (1)'), findsOneWidget);
  });
}
