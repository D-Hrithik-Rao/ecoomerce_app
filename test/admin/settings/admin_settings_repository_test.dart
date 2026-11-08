import 'package:babli_fashion/data/business/repository/admin_settings_repository_impl.dart';
import 'package:babli_fashion/domain/business/entities/integration.dart';
import 'package:babli_fashion/domain/business/entities/store_settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const business = 'Businesses/babli';
  late FakeFirebaseFirestore db;
  late AdminSettingsRepositoryImpl repository;

  setUp(() {
    db = FakeFirebaseFirestore();
    repository = AdminSettingsRepositoryImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'admin1', email: 'admin@babli.test')),
    );
  });

  group('Settings/store', () {
    test('saves exactly the keys the rules accept, stamped', () async {
      var result = await repository.saveStoreSettings(const StoreSettingsEntity(
        shippingFee: 49, freeShippingAbove: 999, contactEmail: ' hi@babli.test ', contactPhone: '+91 90000 00000'));
      expect(result.isRight(), isTrue, reason: '$result');

      var doc = (await db.doc('$business/Settings/store').get()).data()!;
      expect(doc.keys.toSet(), {'shippingFee', 'freeShippingAbove', 'contactEmail', 'contactPhone', 'updatedAt', 'updatedBy'});
      expect(doc['shippingFee'], 49);
      expect(doc['freeShippingAbove'], 999);
      expect(doc['contactEmail'], 'hi@babli.test');
      expect(doc['updatedAt'], isA<Timestamp>());
      expect(doc['updatedBy'], 'admin1');

      var loaded = (await repository.getStoreSettings()).getOrElse(() => const StoreSettingsEntity());
      expect(loaded.shippingFee, 49);
      expect(loaded.freeShippingAbove, 999);
    });

    test('each save writes an admin AuditLog entry in the same batch', () async {
      await repository.saveStoreSettings(const StoreSettingsEntity(shippingFee: 49.5));
      var entry = (await db.collection('$business/AuditLog').get()).docs.single.data();
      expect(entry.keys.toSet(), {'action', 'actorUid', 'actorRole', 'businessId', 'target', 'details', 'createdAt'});
      expect(entry['action'], 'settings.store.update');
      expect(entry['actorUid'], 'admin1');
      expect(entry['actorRole'], 'admin');
      expect(entry['businessId'], 'babli');
      expect(entry['target'], {'type': 'settings', 'id': 'store'});
      // Admin details: text values only (firestore.rules smallAdminAuditDetails).
      expect(entry['details'], {'shippingFee': '49.5', 'freeShippingAbove': ''});
      expect(entry['createdAt'], isA<Timestamp>());
    });

    test('no free shipping is stored as null', () async {
      await repository.saveStoreSettings(const StoreSettingsEntity(shippingFee: 0));
      var doc = (await db.doc('$business/Settings/store').get()).data()!;
      expect(doc.containsKey('freeShippingAbove'), isTrue);
      expect(doc['freeShippingAbove'], isNull);
    });

    test('values the rules refuse are explained and not written', () async {
      var result = await repository.saveStoreSettings(const StoreSettingsEntity(shippingFee: 200000));
      expect(result.isLeft(), isTrue);
      expect((await db.doc('$business/Settings/store').get()).exists, isFalse);
    });

    test('missing settings load as the defaults', () async {
      var loaded = (await repository.getStoreSettings()).getOrElse(() => const StoreSettingsEntity(shippingFee: -1));
      expect(loaded.shippingFee, 99);
      expect(loaded.freeShippingAbove, isNull);
    });
  });

  group('Integrations', () {
    Future<void> seed() async {
      for (var entry in {
        'cod': {'name': 'Cash on Delivery', 'category': 'payment', 'status': 'available', 'needsKeys': false, 'description': 'Pay on delivery'},
        'razorpay': {'name': 'Razorpay', 'category': 'payment', 'status': 'coming_soon', 'needsKeys': true, 'description': ''},
        'shiprocket': {'name': 'Shiprocket', 'category': 'shipping', 'status': 'coming_soon', 'needsKeys': true, 'description': ''},
        'pickup': {'name': 'Store pickup', 'category': 'shipping', 'status': 'available', 'needsKeys': false, 'description': ''},
      }.entries) {
        await db.doc('IntegrationCatalog/${entry.key}').set(entry.value);
      }
      await db.doc('$business/Integrations/cod').set({
        'providerId': 'cod', 'allowed': true, 'keysManagedBy': 'admin', 'enabled': false, 'status': 'off',
        'settings': {'extraCharge': 0, 'maxOrderValue': null},
        'updatedAt': Timestamp.fromDate(DateTime(2026, 11, 1)), 'updatedBy': 'sa1',
      });
      // Not allowed by the Super Admin: hidden.
      await db.doc('$business/Integrations/pickup').set({
        'providerId': 'pickup', 'allowed': false, 'keysManagedBy': 'admin', 'enabled': false, 'status': 'off',
        'settings': {}, 'updatedAt': Timestamp.fromDate(DateTime(2026, 11, 1)), 'updatedBy': 'sa1',
      });
    }

    test('lists allowed providers with catalog names; disallowed are hidden; coming soon are shown', () async {
      await seed();
      var list = (await repository.getIntegrations()).getOrElse(() => []);
      expect(list.map((i) => i.providerId), ['cod', 'razorpay', 'shiprocket']);
      var cod = list.first;
      expect(cod.name, 'Cash on Delivery');
      expect(cod.description, 'Pay on delivery');
      expect(cod.allowed && cod.available, isTrue);
      expect(list.skip(1).every((i) => !i.available), isTrue);
    });

    test('switching COD on writes only enabled, settings, status and the stamp', () async {
      await seed();
      var cod = (await repository.getIntegrations()).getOrElse(() => []).first;
      var result = await repository.saveIntegration(cod.copyWith(
        enabled: true, settings: const CodSettings(extraCharge: 30, maxOrderValue: 4000).toMap()));
      expect(result.isRight(), isTrue, reason: '$result');

      var doc = (await db.doc('$business/Integrations/cod').get()).data()!;
      expect(doc['enabled'], isTrue);
      expect(doc['status'], 'on');
      expect(doc['settings'], {'extraCharge': 30, 'maxOrderValue': 4000});
      expect(doc['updatedBy'], 'admin1');
      expect(doc['updatedAt'], isA<Timestamp>());
      // Super Admin fields untouched.
      expect(doc['allowed'], isTrue);
      expect(doc['keysManagedBy'], 'admin');
      expect(doc['providerId'], 'cod');

      var entry = (await db.collection('$business/AuditLog').get()).docs.single.data();
      expect(entry['action'], 'integration.update');
      expect(entry['target'], {'type': 'integration', 'id': 'cod'});
      expect(entry['details'], {'enabled': 'true', 'extraCharge': '30', 'maxOrderValue': '4000'});
    });

    test('switching off mirrors the status; invalid COD settings are refused', () async {
      await seed();
      var cod = (await repository.getIntegrations()).getOrElse(() => []).first;
      await repository.saveIntegration(cod.copyWith(enabled: false));
      expect((await db.doc('$business/Integrations/cod').get()).data()!['status'], 'off');

      // A limit of 0 means "no limit": stored as null, which the rules accept.
      await repository.saveIntegration(cod.copyWith(settings: {'extraCharge': 10, 'maxOrderValue': 0}));
      expect((await db.doc('$business/Integrations/cod').get()).data()!['settings'], {'extraCharge': 10, 'maxOrderValue': null});
      expect(AdminSettingsRepositoryImpl.codSettingsProblem(const CodSettings(extraCharge: 10, maxOrderValue: 0)), isNotNull);
      expect(AdminSettingsRepositoryImpl.codSettingsProblem(const CodSettings(extraCharge: 200000)), isNotNull);
      expect(AdminSettingsRepositoryImpl.codSettingsProblem(const CodSettings(extraCharge: 10)), isNull);
      var coming = const IntegrationEntity(providerId: 'razorpay', name: 'Razorpay', available: false);
      expect((await repository.saveIntegration(coming)).isLeft(), isTrue);
    });
  });

  group('AMC', () {
    test('reads the summary, the periods and the payments', () async {
      await db.doc(business).set({
        'businessId': 'babli', 'name': 'Babli',
        'amc': {'currentPeriodId': 'p2', 'endDate': '2026-11-30', 'paymentStatus': 'partial', 'state': 'expiring'},
      });
      await db.doc('$business/AmcPeriods/p1').set({
        'startDate': '2025-12-01', 'endDate': '2026-11-30', 'amount': 10000, 'paidAmount': 10000, 'paymentStatus': 'paid'});
      await db.doc('$business/AmcPeriods/p2').set({
        'startDate': '2026-12-01', 'endDate': '2027-11-30', 'amount': 12000, 'paidAmount': 5000,
        'paymentStatus': 'partial', 'paymentLinkUrl': 'https://rzp.io/l/abc'});
      await db.doc('$business/AmcPayments/x').set({
        'periodId': 'p2', 'amount': 5000, 'mode': 'upi', 'reference': 'R1',
        'receivedAt': Timestamp.fromDate(DateTime(2026, 11, 2)), 'receiptNo': 'AMC/26-27/0002'});

      var amc = (await repository.getAmc()).getOrElse(() => throw StateError('failed'));
      expect(amc.currentPeriod!.periodId, 'p2');
      expect(amc.currentPeriod!.paymentLinkUrl, 'https://rzp.io/l/abc');
      expect(amc.currentPeriod!.outstanding, 7000);
      expect(amc.effectiveEndDate, '2026-11-30');
      expect(amc.effectivePaymentStatus, 'partial');
      expect(amc.periods.map((p) => p.periodId), ['p2', 'p1']);
      expect(amc.payments.single.receiptNo, 'AMC/26-27/0002');
      expect(amc.payments.single.modeLabel, 'UPI');
      // No windowDays on the summary: the default window.
      expect(amc.windowDays, 30);
    });

    test('reads amc.windowDays (0-366), else the default 30', () async {
      Future<int> windowOf(Object ? value) async {
        await db.doc(business).set({
          'businessId': 'babli', 'name': 'Babli',
          'amc': {'currentPeriodId': 'p1', 'endDate': '2026-11-30', 'paymentStatus': 'paid', 'state': 'ok',
            if (value != null) 'windowDays': value},
        });
        return (await repository.getAmc()).getOrElse(() => throw StateError('failed')).windowDays;
      }

      expect(await windowOf(15), 15);
      expect(await windowOf(0), 0);
      expect(await windowOf(366), 366);
      expect(await windowOf(400), 30);
      expect(await windowOf('15'), 30);
      expect(await windowOf(null), 30);
    });
  });
}
