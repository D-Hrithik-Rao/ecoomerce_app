import 'package:babli_fashion/data/super_admin/firestore_super_admin_repository.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/licence_key.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

const saUid = 'sa-1';

const acmeProfile = BusinessProfile(
  name: 'Acme Fashion',
  legalName: 'Acme Fashion Pvt Ltd',
  gstin: '27AAPFU0939F1ZV',
  contact: ContactInfo(name: 'Asha', email: 'owner@acme.in', phone: '9876543210'),
  address: PostalAddress(line1: '12 MG Road', city: 'Pune', state: 'Maharashtra', stateCode: '27', pin: '411001'),
  logoUrl: 'https://res.cloudinary.com/demo/acme.png',
  primaryColor: '#E91E63',
  tenantId: 'acme-t1',
  androidAppId: 'com.example.acme',
);

Set<String> keysOf(DocumentSnapshot<Map<String, dynamic>> snap) => snap.data()!.keys.toSet();

void main() {
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;
  late FirestoreSuperAdminRepository repo;
  final now = DateTime(2026, 11, 6, 10);

  setUp(() {
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: saUid, email: 'boss@platform.in'));
    repo = FirestoreSuperAdminRepository(firestore: db, auth: auth, now: () => now);
  });

  Future<void> createAcme() => repo.createBusiness(const NewBusiness(
    businessId: 'acme',
    profile: acmeProfile,
    shippingFee: 79,
    freeShippingAbove: 999,
  ));

  Future<List<Map<String, dynamic>>> audits(String path) async =>
    (await db.collection(path).get()).docs.map((d) => d.data()).toList();

  group('createBusiness', () {
    test('one batch writes the business, Public/profile, Settings/store, Integrations/cod and audit entries', () async {
      await createAcme();

      var biz = await db.doc('Businesses/acme').get();
      expect(keysOf(biz), {
        'businessId', 'name', 'legalName', 'gstin', 'contact', 'address', 'branding', 'tenantId', 'appIds',
        'status', 'lockMode', 'lockReason', 'amc', 'createdAt', 'createdBy', 'updatedAt', 'updatedBy',
      });
      var b = biz.data()!;
      expect(b['businessId'], 'acme');
      expect(b['status'], 'active');
      expect(b['lockMode'], '');
      expect(b['tenantId'], 'acme-t1');
      expect(b['contact'], {'name': 'Asha', 'email': 'owner@acme.in', 'phone': '9876543210'});
      expect(b['branding'], {'logoUrl': 'https://res.cloudinary.com/demo/acme.png', 'primaryColor': '#E91E63'});
      expect(b['appIds'], {'android': 'com.example.acme'});
      expect(b['amc'], {'currentPeriodId': '', 'endDate': '', 'paymentStatus': '', 'state': 'none', 'windowDays': 30});
      expect(b['createdBy'], saUid);
      expect(b['updatedBy'], saUid);
      expect(b['createdAt'], isA<Timestamp>());

      var profile = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect(profile.keys.toSet(), {'name', 'logoUrl', 'primaryColor', 'status', 'lockMode', 'supportEmail', 'supportPhone', 'updatedAt', 'updatedBy'});
      expect(profile['status'], 'active');
      expect(profile['lockMode'], '');
      expect(profile['name'], 'Acme Fashion');
      expect(profile['supportEmail'], 'owner@acme.in');

      var settings = (await db.doc('Businesses/acme/Settings/store').get()).data()!;
      expect(settings.keys.toSet(), {'shippingFee', 'freeShippingAbove', 'contactEmail', 'contactPhone', 'updatedAt', 'updatedBy'});
      expect(settings['shippingFee'], 79);
      expect(settings['freeShippingAbove'], 999);

      var cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
      expect(cod.keys.toSet(), {'providerId', 'allowed', 'keysManagedBy', 'enabled', 'settings', 'status', 'updatedAt', 'updatedBy'});
      expect(cod['allowed'], false);
      expect(cod['enabled'], false);
      expect(cod['status'], 'off');
      expect(cod['keysManagedBy'], 'admin');
      expect(cod['settings'], {'extraCharge': 0, 'maxOrderValue': null});

      var platform = await audits('PlatformAuditLog');
      var business = await audits('Businesses/acme/AuditLog');
      expect(platform, hasLength(1));
      expect(business, hasLength(1));
      for (var entry in [platform.single, business.single]) {
        expect(entry.keys.toSet(), {'action', 'actorUid', 'actorRole', 'businessId', 'target', 'details', 'createdAt'});
        expect(entry['action'], 'business.create');
        expect(entry['actorUid'], saUid);
        expect(entry['actorRole'], 'superAdmin');
        expect(entry['businessId'], 'acme');
        expect(entry['target'], {'type': 'business', 'id': 'acme'});
        expect((entry['details'] as Map).length, lessThanOrEqualTo(30));
      }
    });

    test('refuses an id that exists or is invalid', () async {
      await createAcme();
      expect(createAcme, throwsA(isA<SuperAdminException>()));
      expect(
        () => repo.createBusiness(const NewBusiness(businessId: 'Bad Id', profile: acmeProfile, shippingFee: 0)),
        throwsA(isA<SuperAdminException>()),
      );
    });
  });

  group('profile and lock', () {
    test('updateProfile mirrors Public/profile with the current lock state', () async {
      await createAcme();
      await repo.setLock('acme', locked: true, mode: 'admin', reason: 'AMC unpaid');
      await repo.updateProfile('acme', const BusinessProfile(name: 'Acme Two', tenantId: 'acme-t1', primaryColor: '#000000'));
      var b = (await db.doc('Businesses/acme').get()).data()!;
      expect(b['name'], 'Acme Two');
      expect(b['createdBy'], saUid);
      var p = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect(p['name'], 'Acme Two');
      expect(p['primaryColor'], '#000000');
      expect(p['status'], 'locked');
      expect(p['lockMode'], 'admin');
    });

    test('lock and unlock write the business and Public/profile together', () async {
      await createAcme();
      await repo.setLock('acme', locked: true, mode: 'all', reason: '  AMC unpaid  ');
      var b = (await db.doc('Businesses/acme').get()).data()!;
      var p = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect([b['status'], b['lockMode'], b['lockReason']], ['locked', 'all', 'AMC unpaid']);
      expect([p['status'], p['lockMode']], ['locked', 'all']);
      expect(p['updatedBy'], saUid);

      await repo.setLock('acme', locked: false);
      b = (await db.doc('Businesses/acme').get()).data()!;
      p = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect([b['status'], b['lockMode'], b['lockReason']], ['active', '', '']);
      expect([p['status'], p['lockMode']], ['active', '']);

      var actions = (await audits('PlatformAuditLog')).map((e) => e['action']).toList();
      expect(actions, containsAll(['business.lock', 'business.unlock']));
      expect((await audits('Businesses/acme/AuditLog')).where((e) => e['action'] == 'business.lock').single['details'],
        {'mode': 'all', 'reason': 'AMC unpaid'});
    });

    test('locking needs a mode and a reason', () async {
      await createAcme();
      expect(() => repo.setLock('acme', locked: true, mode: 'admin', reason: ' '), throwsA(isA<SuperAdminException>()));
      expect(() => repo.setLock('acme', locked: true, mode: 'x', reason: 'r'), throwsA(isA<SuperAdminException>()));
    });
  });

  group('keys and admins', () {
    test('generateKey stores only the hash (as doc id), last4 and the expiry from defaults', () async {
      await createAcme();
      await db.doc('PlatformSettings/defaults').set({'keyExpiryDays': 10, 'reminderDaysBefore': [7], 'reminderRepeatAfterDays': 7, 'defaultShippingFee': 99});
      var generated = await repo.generateKey('acme', label: ' Owner ', boundEmail: ' Owner@Acme.IN ');

      expect(LicenceKey.isWellFormed(generated.key), isTrue);
      expect(generated.keyId, LicenceKey.hashOf(generated.key));
      var snap = await db.doc('Businesses/acme/AdminKeys/${generated.keyId}').get();
      expect(snap.exists, isTrue);
      var d = snap.data()!;
      expect(d.keys.toSet(), {'keyHash', 'last4', 'label', 'boundEmail', 'status', 'expiresAt', 'createdAt', 'createdBy'});
      expect(d['keyHash'], generated.keyId);
      expect(d['last4'], LicenceKey.normalise(generated.key).substring(12));
      expect(d['label'], 'Owner');
      expect(d['boundEmail'], 'owner@acme.in');
      expect(d['status'], 'unused');
      expect((d['expiresAt'] as Timestamp).toDate(), now.add(const Duration(days: 10)));
      expect(d.values.whereType<String>().any((v) => v.contains(LicenceKey.normalise(generated.key))), isFalse);
      var audit = (await audits('PlatformAuditLog')).firstWhere((e) => e['action'] == 'admin_key.generate');
      expect(audit.toString(), isNot(contains(LicenceKey.normalise(generated.key))));
    });

    test('generateKey defaults to 30 days and revokeKey marks the key revoked', () async {
      await createAcme();
      var generated = await repo.generateKey('acme');
      var d = (await db.doc('Businesses/acme/AdminKeys/${generated.keyId}').get()).data()!;
      expect((d['expiresAt'] as Timestamp).toDate(), now.add(const Duration(days: 30)));
      await repo.revokeKey('acme', generated.keyId);
      d = (await db.doc('Businesses/acme/AdminKeys/${generated.keyId}').get()).data()!;
      expect(d['status'], 'revoked');
      expect(d['revokedBy'], saUid);
      expect(d['revokedAt'], isA<Timestamp>());
      var keys = await repo.watchKeys('acme').first;
      expect(keys.single.displayStatus(now), 'revoked');
    });

    test('removeAdmin clears the role and marks the registry removed in one batch', () async {
      await createAcme();
      await db.doc('Businesses/acme/Users/u1').set({'role': 'admin', 'email': 'a@acme.in'});
      await db.doc('Businesses/acme/Admins/u1').set({'uid': 'u1', 'email': 'a@acme.in', 'name': 'A', 'keyId': 'k', 'status': 'active'});
      await repo.removeAdmin('acme', 'u1');
      expect((await db.doc('Businesses/acme/Users/u1').get()).data()!['role'], '');
      var a = (await db.doc('Businesses/acme/Admins/u1').get()).data()!;
      expect(a['status'], 'removed');
      expect(a['removedBy'], saUid);
      expect(a['removedAt'], isA<Timestamp>());
      var admins = await repo.watchAdmins('acme').first;
      expect(admins.single.isActive, isFalse);
    });

    test('removeAdmin still marks the registry when the user profile is gone', () async {
      await createAcme();
      await db.doc('Businesses/acme/Admins/u2').set({'uid': 'u2', 'email': 'b@acme.in', 'name': 'B', 'keyId': 'k', 'status': 'active'});
      await repo.removeAdmin('acme', 'u2');
      expect((await db.doc('Businesses/acme/Admins/u2').get()).data()!['status'], 'removed');
      expect((await db.doc('Businesses/acme/Users/u2').get()).exists, isFalse);
    });
  });

  group('AMC', () {
    test('periods, payments with receipt numbers from the counter, and the amc summary', () async {
      await createAcme();
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-15', endDate: '2027-11-14', amount: 12000, notes: 'Year 1');
      var period = (await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!;
      expect(period.keys.toSet(), {
        'startDate', 'endDate', 'amount', 'paidAmount', 'paymentStatus', 'notes', 'paymentLinkUrl',
        'createdAt', 'createdBy', 'updatedAt', 'updatedBy',
      });
      expect(period['paymentStatus'], 'unpaid');
      var amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc, {'currentPeriodId': p1, 'endDate': '2027-11-14', 'paymentStatus': 'unpaid', 'state': 'ok', 'windowDays': 30});

      var r1 = await repo.recordPayment('acme', periodId: p1, amount: 5000, mode: 'upi', reference: 'UTR1', receivedAt: DateTime(2026, 11, 6, 12));
      expect(r1, 'AMC/26-27/0001');
      var counter = (await db.doc('PlatformCounters/receipt_26-27').get()).data()!;
      expect(counter['next'], 2);
      var firstPayment = (await db.collection('Businesses/acme/AmcPayments').where('receiptNo', isEqualTo: r1).get()).docs.single;
      expect(counter['lastPayment'], 'Businesses/acme/AmcPayments/${firstPayment.id}');
      expect(counter.keys.toSet(), {'next', 'lastPayment'});
      period = (await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!;
      expect(period['paidAmount'], 5000);
      expect(period['paymentStatus'], 'partial');
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['paymentStatus'], 'partial');

      var r2 = await repo.recordPayment('acme', periodId: p1, amount: 7000, mode: 'bank', receivedAt: DateTime(2027, 1, 10, 12));
      expect(r2, 'AMC/26-27/0002');
      expect((await db.doc('PlatformCounters/receipt_26-27').get()).data()!['next'], 3);
      period = (await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!;
      expect(period['paymentStatus'], 'paid');
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['paymentStatus'], 'paid');

      // A payment in the next financial year starts a new counter.
      var r3 = await repo.recordPayment('acme', periodId: p1, amount: 1, mode: 'cash', receivedAt: DateTime(2027, 4, 2, 12));
      expect(r3, 'AMC/27-28/0001');
      expect((await db.doc('PlatformCounters/receipt_27-28').get()).data()!['next'], 2);

      var payments = (await db.collection('Businesses/acme/AmcPayments').get()).docs.map((d) => d.data()).toList();
      expect(payments, hasLength(3));
      var first = payments.firstWhere((p) => p['receiptNo'] == 'AMC/26-27/0001');
      expect(first.keys.toSet(), {'periodId', 'amount', 'mode', 'reference', 'receivedAt', 'receiptNo', 'recordedBy', 'createdAt'});
      expect(first['recordedBy'], saUid);
      expect(first['periodId'], p1);
      var paymentAudits = (await audits('Businesses/acme/AuditLog')).where((e) => e['action'] == 'amc.payment.record');
      expect(paymentAudits, hasLength(3));
    });

    test('a renewal becomes the period to pay; the reminders wait for its payment', () async {
      await createAcme();
      var p1 = await repo.createPeriod('acme', startDate: '2025-12-01', endDate: '2026-11-30', amount: 10000);
      var amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['state'], 'expiring');
      var p2 = await repo.createPeriod('acme', startDate: '2026-12-01', endDate: '2027-11-30', amount: 10000);
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['currentPeriodId'], p2);
      // coverage-amc-renewal-hides-reminder: the unpaid renewal does not
      // move the expiry reminder a year ahead.
      expect(amc['endDate'], '2026-11-30');
      expect(amc['state'], 'expiring');

      await repo.setPaymentLink('acme', p2, 'https://rzp.io/l/abc');
      expect((await db.doc('Businesses/acme/AmcPeriods/$p2').get()).data()!['paymentLinkUrl'], 'https://rzp.io/l/abc');
      expect(() => repo.setPaymentLink('acme', p2, 'http://insecure'), throwsA(isA<SuperAdminException>()));

      // Paying the older period does not move the summary away from the renewal.
      await repo.recordPayment('acme', periodId: p1, amount: 10000, mode: 'cheque', receivedAt: DateTime(2026, 11, 1, 12));
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['currentPeriodId'], p2);
      expect(amc['paymentStatus'], 'unpaid');
      expect(amc['endDate'], '2026-11-30');

      // Paying the renewal (ahead of its start) moves the reminders to its end.
      await repo.recordPayment('acme', periodId: p2, amount: 10000, mode: 'upi', receivedAt: DateTime(2026, 11, 6, 12));
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['currentPeriodId'], p2);
      expect(amc['paymentStatus'], 'paid');
      expect(amc['endDate'], '2027-11-30');
      expect(amc['state'], 'ok');
    });

    test('rejects invalid payments and periods', () async {
      await createAcme();
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-01', endDate: '2027-10-31', amount: 100);
      expect(() => repo.recordPayment('acme', periodId: p1, amount: 0, mode: 'upi', receivedAt: now), throwsA(isA<SuperAdminException>()));
      expect(() => repo.recordPayment('acme', periodId: p1, amount: 1, mode: 'card', receivedAt: now), throwsA(isA<SuperAdminException>()));
      expect(() => repo.createPeriod('acme', startDate: '2027-01-01', endDate: '2026-01-01', amount: 1), throwsA(isA<SuperAdminException>()));
    });
  });

  group('integrations and platform settings', () {
    test('allowed:false forces enabled:false and status mirrors enabled', () async {
      await createAcme();
      // The business admin switched COD on earlier.
      await db.doc('Businesses/acme/Integrations/cod').update({'allowed': true, 'enabled': true, 'status': 'on'});
      await repo.setIntegrationAccess('acme', 'cod', allowed: true, keysManagedBy: 'superAdmin');
      var cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
      expect([cod['allowed'], cod['enabled'], cod['status'], cod['keysManagedBy']], [true, true, 'on', 'superAdmin']);

      await repo.setIntegrationAccess('acme', 'cod', allowed: false, keysManagedBy: 'admin');
      cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
      expect([cod['allowed'], cod['enabled'], cod['status']], [false, false, 'off']);

      await repo.setIntegrationAccess('acme', 'cod', allowed: true, keysManagedBy: 'admin');
      cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
      expect([cod['allowed'], cod['enabled'], cod['status']], [true, false, 'off']);
    });

    test('a missing integration is created switched off', () async {
      await createAcme();
      await repo.setIntegrationAccess('acme', 'razorpay', allowed: false, keysManagedBy: 'admin');
      var d = (await db.doc('Businesses/acme/Integrations/razorpay').get()).data()!;
      expect(d['enabled'], false);
      expect(d['status'], 'off');
      expect(d['settings'], <String, dynamic>{});
    });

    test('seed catalog, branding and defaults are stamped and audited', () async {
      await repo.seedCatalog();
      var catalog = await repo.watchCatalog().first;
      expect(catalog.map((c) => c.id).toList(), ['cod', 'razorpay', 'shiprocket', 'unicommerce']);
      expect(catalog.first.isAvailable, isTrue);

      await repo.saveBranding(const PlatformBranding(platformName: 'ShopGrid', copyrightText: '© 2026 ShopGrid'));
      var branding = (await db.doc('PlatformSettings/branding').get()).data()!;
      expect(branding['platformName'], 'ShopGrid');
      expect(branding['updatedBy'], saUid);
      expect((await repo.watchBranding().first).footer, '© 2026 ShopGrid · Powered by ShopGrid');

      await repo.saveDefaults(const PlatformDefaults(keyExpiryDays: 14));
      var defaults = (await db.doc('PlatformSettings/defaults').get()).data()!;
      expect(defaults.keys.toSet(), {'reminderDaysBefore', 'reminderRepeatAfterDays', 'keyExpiryDays', 'defaultShippingFee', 'updatedAt', 'updatedBy'});
      expect((await repo.getDefaults()).keyExpiryDays, 14);

      var actions = (await audits('PlatformAuditLog')).map((e) => e['action']).toSet();
      expect(actions, containsAll(['catalog.seed', 'platform.branding.update', 'platform.defaults.update']));
      for (var e in await audits('PlatformAuditLog')) {
        expect(e['actorRole'], 'superAdmin');
        expect(e.containsKey('businessId'), isFalse);
      }
    });
  });
}
