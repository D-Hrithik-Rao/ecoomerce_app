// Regression tests for the multi-business v1 review findings in the Super
// Admin area (one group per finding id).
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:babli_fashion/data/super_admin/firestore_super_admin_repository.dart';
import 'package:babli_fashion/data/super_admin/super_admin_auth_service.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/logic/dashboard_summary.dart';
import 'package:babli_fashion/domain/super_admin/logic/licence_key.dart';
import 'package:babli_fashion/domain/super_admin/logic/share_links.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/super_admin/session/super_admin_session.dart';
import 'package:babli_fashion/presentation/super_admin/super_admin_router.dart';
import 'package:babli_fashion/presentation/super_admin/widgets/sa_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'racing_firestore.dart';
import 'sa_test_support.dart';

const saUid = 'sa-1';

const acme = NewBusiness(
  businessId: 'acme',
  profile: BusinessProfile(
    name: 'Acme Fashion',
    contact: ContactInfo(name: 'Asha', email: 'owner@acme.in', phone: '9876543210'),
    tenantId: 'acme-t1',
  ),
  shippingFee: 79,
);

/// A business-tenant account (MockUser does not implement tenantId).
// ignore: must_be_immutable
class _TenantUser extends MockUser {
  _TenantUser() : super(uid: saUid, email: 'boss@platform.in');

  @override
  String ? get tenantId => 'acme-t1';
}

/// Lets a test make the PlatformAdmins check fail like a device offline.
class _FlakyAuthService extends SuperAdminAuthService {
  Object ? error;

  _FlakyAuthService({required super.auth, required super.firestore});

  @override
  Future<bool> isActiveSuperAdmin(User user) async {
    var e = error;
    if (e != null) throw e;
    return super.isActiveSuperAdmin(user);
  }
}

Future<void> _drain() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String _iso(DateTime d) => AmcLogic.formatDate(d);

/// Scrolls only the nearest sideways-scrolling table so [target] is in view.
Future<void> _revealInTable(WidgetTester tester, Finder target) async {
  for (var element in find.ancestor(of: target, matching: find.byType(Scrollable)).evaluate()) {
    var state = (element as StatefulElement).state as ScrollableState;
    if (state.axisDirection != AxisDirection.right) continue;
    var box = tester.renderObject<RenderBox>(target);
    var right = box.localToGlobal(box.size.bottomRight(Offset.zero)).dx;
    var view = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    if (right > view - 8) {
      var by = right - view + 48;
      state.position.jumpTo((state.position.pixels + by).clamp(0.0, state.position.maxScrollExtent));
    }
    break;
  }
  await tester.pump();
}

void main() {
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;
  final now = DateTime(2026, 11, 6, 10);

  setUp(() async {
    await sl.reset();
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: saUid, email: 'boss@platform.in'));
  });

  FirestoreSuperAdminRepository repoOn(FirebaseFirestore firestore) =>
    FirestoreSuperAdminRepository(firestore: firestore, auth: auth, now: () => now);

  Future<List<Map<String, dynamic>>> docsOf(String path) async =>
    (await db.collection(path).get()).docs.map((d) => d.data()).toList();

  // ------------------------------------------------ superadmin-amc-no-period-edit
  group('superadmin-amc-no-period-edit', () {
    test('a period longer than 3 years (a typo such as 2072 for 2027) is refused', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      await expectLater(
        repo.createPeriod('acme', startDate: '2026-11-07', endDate: '2072-11-06', amount: 12000),
        throwsA(isA<SuperAdminException>()),
      );
      expect((await db.collection('Businesses/acme/AmcPeriods').get()).docs, isEmpty);
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['endDate'], '');
      // Exactly 3 years is still accepted.
      await repo.createPeriod('acme', startDate: '2026-11-07', endDate: '2029-11-06', amount: 1);
    });

    test('updatePeriod corrects a typo and the amc summary follows', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-07', endDate: '2027-11-06', amount: 12000);
      // Renewal typed with 2029 instead of 2028: it becomes the period to
      // pay; the reminders stay on p1's end until it is paid.
      var p2 = await repo.createPeriod('acme', startDate: '2027-11-07', endDate: '2029-11-06', amount: 12000, notes: 'Year 2');
      var amc = (await db.doc('Businesses/acme').get()).data()!['amc'] as Map;
      expect([amc['currentPeriodId'], amc['endDate']], [p2, '2027-11-06']);

      await repo.updatePeriod('acme', p2, startDate: '2027-11-07', endDate: '2028-11-06', amount: 12000, notes: 'Year 2');
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'] as Map;
      expect([amc['currentPeriodId'], amc['endDate'], amc['state']], [p2, '2027-11-06', 'ok']);
      var period = (await db.doc('Businesses/acme/AmcPeriods/$p2').get()).data()!;
      expect(period.keys.toSet(), {
        'startDate', 'endDate', 'amount', 'paidAmount', 'paymentStatus', 'notes', 'paymentLinkUrl',
        'createdAt', 'createdBy', 'updatedAt', 'updatedBy',
      });
      expect([period['endDate'], period['notes'], period['createdBy'], period['updatedBy']], ['2028-11-06', 'Year 2', saUid, saUid]);

      // A period moved before the other one hands the summary back to it;
      // the earlier (first, unpaid) period now sets the valid-through date.
      await repo.recordPayment('acme', periodId: p1, amount: 5000, mode: 'upi', receivedAt: DateTime(2026, 11, 6, 12));
      await repo.updatePeriod('acme', p2, startDate: '2025-11-07', endDate: '2026-11-06', amount: 12000);
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'] as Map;
      expect([amc['currentPeriodId'], amc['endDate'], amc['paymentStatus']], [p1, '2026-11-06', 'partial']);

      var audits = (await docsOf('Businesses/acme/AuditLog')).where((e) => e['action'] == 'amc.period.update').toList();
      expect(audits, hasLength(2));
      expect((audits.firstWhere((e) => (e['details'] as Map)['endDate'] == '2028-11-06')['details'] as Map)['previousEndDate'],
        '2029-11-06');
      expect((await docsOf('PlatformAuditLog')).where((e) => e['action'] == 'amc.period.update'), hasLength(2));
    });

    test('updatePeriod keeps the paid amount and recomputes the payment status', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-07', endDate: '2027-11-06', amount: 50000);
      await repo.recordPayment('acme', periodId: p1, amount: 5000, mode: 'bank', receivedAt: DateTime(2026, 11, 6, 12));
      // The amount was meant to be 5000: now fully paid.
      await repo.updatePeriod('acme', p1, startDate: '2026-11-07', endDate: '2027-11-06', amount: 5000);
      var period = (await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!;
      expect([period['amount'], period['paidAmount'], period['paymentStatus']], [5000, 5000, 'paid']);
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['paymentStatus'], 'paid');
      expect((await db.collection('Businesses/acme/AmcPayments').get()).docs, hasLength(1));
    });

    test('updatePeriod refuses invalid input and unknown periods', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-07', endDate: '2027-11-06', amount: 100);
      await expectLater(repo.updatePeriod('acme', p1, startDate: '2026-11-07', endDate: '2072-11-06', amount: 100),
        throwsA(isA<SuperAdminException>()));
      await expectLater(repo.updatePeriod('acme', p1, startDate: '2027-11-07', endDate: '2026-11-06', amount: 100),
        throwsA(isA<SuperAdminException>()));
      await expectLater(repo.updatePeriod('acme', p1, startDate: '2026-11-07', endDate: '2027-11-06', amount: -1),
        throwsA(isA<SuperAdminException>()));
      await expectLater(repo.updatePeriod('acme', 'nope', startDate: '2026-11-07', endDate: '2027-11-06', amount: 1),
        throwsA(isA<SuperAdminException>()));
      expect((await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!['endDate'], '2027-11-06');
    });

    testWidgets('AMC tab: Edit corrects a period; an overpayment asks first', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await seedBusiness(db, 'acme');
      var repo = repoOn(db);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-15', endDate: '2028-11-14', amount: 12000);
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme?tab=amc',
        size: const Size(1400, 1800));

      // The periods table scrolls sideways; ensureVisible would also move the
      // TabBarView, so only the table is scrolled.
      await _revealInTable(tester, find.byKey(ValueKey('edit-period-$p1')));
      await tester.tap(find.byKey(ValueKey('edit-period-$p1')));
      await settle(tester);
      expect(find.text('Edit AMC period'), findsOneWidget);
      // More than 3 years is refused in the form.
      await enterVisible(tester, find.byKey(const ValueKey('period-end')), '2072-11-14');
      await tapVisible(tester, find.byKey(const ValueKey('period-save')));
      await settle(tester);
      expect(find.textContaining('at most ${AmcLogic.maxPeriodYears} years'), findsOneWidget);
      await enterVisible(tester, find.byKey(const ValueKey('period-end')), '2027-11-14');
      await tapVisible(tester, find.byKey(const ValueKey('period-save')));
      await settle(tester, 20);
      expect((await db.doc('Businesses/acme/AmcPeriods/$p1').get()).data()!['endDate'], '2027-11-14');
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['endDate'], '2027-11-14');

      await _revealInTable(tester, find.byKey(ValueKey('record-payment-$p1')));
      await tester.tap(find.byKey(ValueKey('record-payment-$p1')));
      await settle(tester);
      await enterVisible(tester, find.byKey(const ValueKey('payment-amount')), '120000');
      await tapVisible(tester, find.byKey(const ValueKey('payment-save')));
      await settle(tester);
      expect(find.text('More than the outstanding amount'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await settle(tester, 20);
      expect((await db.collection('Businesses/acme/AmcPayments').get()).docs, isEmpty);
    });

    testWidgets('AMC tab: a new period that overlaps another asks first', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await seedBusiness(db, 'acme');
      await repoOn(db).createPeriod('acme', startDate: '2026-11-15', endDate: '2027-11-14', amount: 12000);
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme?tab=amc');

      await tapVisible(tester, find.byKey(const ValueKey('new-period')));
      await settle(tester);
      await enterVisible(tester, find.byKey(const ValueKey('period-start')), '2027-06-01');
      await enterVisible(tester, find.byKey(const ValueKey('period-end')), '2028-05-31');
      await enterVisible(tester, find.byKey(const ValueKey('period-amount')), '12000');
      await tapVisible(tester, find.byKey(const ValueKey('period-save')));
      await settle(tester);
      expect(find.text('Periods overlap'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await settle(tester, 20);
      expect((await db.collection('Businesses/acme/AmcPeriods').get()).docs, hasLength(1));
    });
  });

  // ------------------------------------------- superadmin-reminder-defaults-ignored
  group('superadmin-reminder-defaults-ignored', () {
    testWidgets('the dashboard uses the largest "reminder days before" as the expiring window', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await db.doc('PlatformSettings/defaults').set({
        'reminderDaysBefore': [60, 30, 7],
        'reminderRepeatAfterDays': 7,
        'keyExpiryDays': 30,
        'defaultShippingFee': 99,
      });
      await seedBusiness(db, 'acme');
      var today = DateTime.now();
      var end = _iso(DateTime(today.year, today.month, today.day + 45));
      await db.doc('Businesses/acme').update({
        'amc': {'currentPeriodId': 'p1', 'endDate': end, 'paymentStatus': 'unpaid', 'state': 'ok'},
      });
      await pumpApp(tester, db: db, auth: auth);
      expect(find.text('AMC expiring soon (1)'), findsOneWidget);
      expect(find.text('AMC expiring (60 days)'), findsOneWidget);

      // The businesses list uses the same window for its AMC pill.
      await tester.tap(find.text('Businesses').first);
      await settle(tester);
      expect(find.text('Acme Fashion'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is AmcStatePill && w.state == 'expiring'), findsOneWidget);
    });

    test('reminder due today: the offsets before expiry, then every N days after it', () {
      var today = DateTime(2026, 11, 7);
      String inDays(int n) => _iso(DateTime(2026, 11, 7 + n));
      bool due(int n) => AmcLogic.reminderDueToday(inDays(n), today, reminderDaysBefore: const [60, 30, 7], repeatAfterDays: 5);
      expect([due(60), due(45), due(30), due(7), due(1), due(0)], [true, false, true, true, false, false]);
      // Expired: the day after the end date, then every 5 days.
      expect([due(-1), due(-2), due(-6), due(-11), due(-12)], [true, false, true, true, false]);
      expect(AmcLogic.reminderDueToday('', today, reminderDaysBefore: const [0], repeatAfterDays: 7), isFalse);
      expect(AmcLogic.reminderWindowDays(const [7, 60, 30]), 60);
      expect(AmcLogic.reminderWindowDays(const []), 0);
    });

    test('DashboardSummary.compute takes the window and the due list from the defaults', () {
      var today = DateTime(2026, 11, 7);
      BusinessRecord b(String id, int days) => BusinessRecord(
        id: id,
        profile: BusinessProfile(name: id),
        amc: AmcSummary(currentPeriodId: 'p-$id', endDate: _iso(DateTime(2026, 11, 7 + days)), paymentStatus: 'unpaid'),
      );
      var list = [b('a', 45), b('b', 30), b('c', 90), b('d', -1)];
      var standard = DashboardSummary.compute(list, today);
      expect(standard.windowDays, 30);
      expect(standard.expiring.map((x) => x.id), ['b']);
      var custom = DashboardSummary.compute(list, today,
        defaults: const PlatformDefaults(reminderDaysBefore: [60, 45, 7], reminderRepeatAfterDays: 7));
      expect(custom.windowDays, 60);
      expect(custom.expiring.map((x) => x.id), ['b', 'a']);
      expect(custom.reminderDue.map((x) => x.id), ['d', 'a']);
      expect(DashboardSummary.matchesAmcFilter(list[0], AmcFilter.expiring, today, windowDays: 60), isTrue);
      expect(DashboardSummary.matchesAmcFilter(list[0], AmcFilter.expiring, today), isFalse);
    });
  });

  // ----------------------------------------------------------------- rules-sec-07
  group('rules-sec-07', () {
    test('business-readable audit entries never hold the key hash', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var generated = await repo.generateKey('acme', label: 'Co-admin');
      await repo.revokeKey('acme', generated.keyId);

      var business = await docsOf('Businesses/acme/AuditLog');
      var keyEntries = business.where((e) => '${e['action']}'.startsWith('admin_key.')).toList();
      expect(keyEntries, hasLength(2));
      for (var e in keyEntries) {
        expect('$e', isNot(contains(generated.keyId)), reason: '${e['action']}');
        expect('$e', isNot(contains(LicenceKey.normalise(generated.key))));
      }
      // The Super Admin-only platform log keeps the key id for support.
      var platform = await docsOf('PlatformAuditLog');
      expect(platform.where((e) => (e['target'] as Map)['id'] == generated.keyId), hasLength(2));
    });
  });

  // ------------------------------------------------------- superadmin-offline-signout
  group('superadmin-offline-signout', () {
    test('a transient error while checking PlatformAdmins keeps the session and offers a retry', () async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      var service = _FlakyAuthService(auth: auth, firestore: db)
        ..error = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: 'offline');
      var session = SuperAdminSession(service)..start();
      await _drain();

      expect(auth.currentUser, isNotNull, reason: 'the persisted session must survive a network error');
      expect(session.status, isNot(SuperAdminStatus.signedOut));
      expect(session.status, SuperAdminStatus.checkFailed);
      expect(session.isSuperAdmin, isFalse);
      expect(session.message, startsWith(SuperAdminSession.checkFailedMessage));
      // Every page is still guarded.
      expect(superAdminRedirect(session.status, Uri.parse('/businesses')), '/login?from=%2Fbusinesses');

      // Back online: Retry lets the Super Admin in without the password.
      service.error = null;
      await session.retry();
      expect(session.status, SuperAdminStatus.superAdmin);
      expect(session.uid, saUid);
      session.dispose();
    });

    testWidgets('the login page offers Retry (opening the remembered page) and Sign out', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await seedBusiness(db, 'acme');
      var service = _FlakyAuthService(auth: auth, firestore: db)
        ..error = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: 'offline');
      await pumpApp(tester, db: db, auth: auth, authService: service, initialLocation: '/businesses');

      expect(find.byKey(const ValueKey('check-failed')), findsOneWidget);
      expect(find.byKey(const ValueKey('not-super-admin')), findsNothing);
      expect(find.byKey(const ValueKey('login-submit')), findsNothing);
      expect(find.text('Acme Fashion'), findsNothing);
      expect(auth.currentUser, isNotNull);

      // Still offline: Retry keeps the panel.
      await tester.tap(find.byKey(const ValueKey('retry-check')));
      await settle(tester);
      expect(find.byKey(const ValueKey('check-failed')), findsOneWidget);

      service.error = null;
      await tester.tap(find.byKey(const ValueKey('retry-check')));
      await settle(tester);
      expect(sl<SuperAdminSession>().isSuperAdmin, isTrue);
      expect(find.text('Acme Fashion'), findsOneWidget);
    });

    testWidgets('Sign out from the failed-check panel shows the sign-in form', (tester) async {
      var service = _FlakyAuthService(auth: auth, firestore: db)
        ..error = FirebaseException(plugin: 'cloud_firestore', code: 'deadline-exceeded');
      await pumpApp(tester, db: db, auth: auth, authService: service);
      await tester.tap(find.byKey(const ValueKey('check-sign-out')));
      await settle(tester);
      expect(auth.currentUser, isNull);
      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      expect(find.byKey(const ValueKey('not-super-admin')), findsNothing);
    });

    test('permission-denied is still a refusal and signs out', () async {
      var service = _FlakyAuthService(auth: auth, firestore: db)
        ..error = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
      var session = SuperAdminSession(service)..start();
      await _drain();
      expect(auth.currentUser, isNull);
      expect(session.status, SuperAdminStatus.signedOut);
      expect(session.message, startsWith(SuperAdminSession.notSuperAdminMessage));
      session.dispose();
    });
  });

  // -------------------------------------------------------- superadmin-deeplink-lost
  group('superadmin-deeplink-lost', () {
    Uri u(String s) => Uri.parse(s);

    test('a signed-out deep link survives /loading -> /login -> sign-in', () {
      const target = '/businesses/acme?tab=amc';
      var loading = superAdminRedirect(SuperAdminStatus.initializing, u(target))!;
      expect(loading, '/loading?from=${Uri.encodeComponent(target)}');
      var login = superAdminRedirect(SuperAdminStatus.signedOut, u(loading))!;
      expect(login, '/login?from=${Uri.encodeComponent(target)}');
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u(login)), isNull);
      // Signing in: checking on /login keeps the target, then it is opened.
      var checking = superAdminRedirect(SuperAdminStatus.checking, u(login))!;
      expect(checking, '/loading?from=${Uri.encodeComponent(target)}');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u(checking)), target);
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u(login)), target);
    });

    test('unsafe targets are never carried over', () {
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/loading?from=https://evil.example')), '/login');
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/loading?from=//evil.example')), '/login');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/login?from=//evil.example')), '/');
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/')), '/login');
    });
  });

  // ------------------------------------------------------- superadmin-lockmode-switch
  group('superadmin-lockmode-switch', () {
    testWidgets('a locked business can move from "admin" to "all" without an unlock', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await seedBusiness(db, 'acme', status: 'locked');
      await db.doc('Businesses/acme').update({'lockMode': 'admin', 'lockReason': 'AMC unpaid'});
      await db.doc('Businesses/acme/Public/profile').update({'lockMode': 'admin'});
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme');

      expect(find.byKey(const ValueKey('unlock-business')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('change-lock')));
      await settle(tester);
      expect(find.text('Change lock'), findsWidgets);
      await tester.tap(find.text('Admin panel and store'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('lock-confirm')));
      await settle(tester, 20);

      var b = (await db.doc('Businesses/acme').get()).data()!;
      var p = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect([b['status'], b['lockMode'], b['lockReason']], ['locked', 'all', 'AMC unpaid']);
      expect([p['status'], p['lockMode']], ['locked', 'all']);
      var actions = (await docsOf('PlatformAuditLog')).map((e) => e['action']).toList();
      expect(actions, contains('business.lock'));
      expect(actions, isNot(contains('business.unlock')));
    });
  });

  // ---------------------------------------------- superadmin-integration-access-race
  group('superadmin-integration-access-race', () {
    test('an admin switching COD on between the read and the write does not make the change fail', () async {
      var racing = RacingFirestore(db);
      var repo = repoOn(racing);
      await repo.createBusiness(acme);
      await db.doc('Businesses/acme/Integrations/cod').update({'allowed': true});
      // firestore.rules validIntegrationAccessUpdate: while allowed, enabled
      // must stay what the server holds.
      racing.guard = (path, current, data) {
        if (!path.endsWith('/Integrations/cod') || current == null) return null;
        if (data['allowed'] == true && data['enabled'] != (current['enabled'] ?? false)) {
          return 'enabled changed by the Super Admin';
        }
        return null;
      };
      racing.onNextCommit = () => db.doc('Businesses/acme/Integrations/cod').update({'enabled': true, 'status': 'on'});

      await repo.setIntegrationAccess('acme', 'cod', allowed: true, keysManagedBy: 'superAdmin');

      var cod = (await db.doc('Businesses/acme/Integrations/cod').get()).data()!;
      expect([cod['allowed'], cod['enabled'], cod['status'], cod['keysManagedBy']], [true, true, 'on', 'superAdmin']);
    });

    test('a period created at the same time by another Super Admin is not hidden from the amc summary', () async {
      var racing = RacingFirestore(db);
      var repo = repoOn(racing);
      await repo.createBusiness(acme);
      String ? otherId;
      racing.onNextCommit = () async {
        // Another device creates a later renewal (same shape as createPeriod).
        otherId = await repoOn(db).createPeriod('acme', startDate: '2027-11-15', endDate: '2028-11-14', amount: 12000);
      };

      await repo.createPeriod('acme', startDate: '2026-11-15', endDate: '2027-11-14', amount: 12000);

      var amc = (await db.doc('Businesses/acme').get()).data()!['amc'] as Map;
      expect(otherId, isNotNull);
      expect(amc['currentPeriodId'], otherId);
      // The unpaid renewal does not move the valid-through date.
      expect(amc['endDate'], '2027-11-14');
    });
  });

  // --------------------------------------------------------- superadmin-tests-no-rules
  group('superadmin-tests-no-rules', () {
    testWidgets('a business-tenant account is refused even with an active PlatformAdmins record', (tester) async {
      await db.doc('PlatformAdmins/$saUid').set({'active': true});
      await seedBusiness(db, 'acme');
      var tenantAuth = MockFirebaseAuth(signedIn: true, mockUser: _TenantUser());
      expect(SuperAdminAuthService.tenantOf(tenantAuth.currentUser!), 'acme-t1');
      await pumpApp(tester, db: db, auth: tenantAuth, initialLocation: '/businesses');

      expect(find.byKey(const ValueKey('not-super-admin')), findsOneWidget);
      expect(find.text('Acme Fashion'), findsNothing);
      expect(tenantAuth.currentUser, isNull);
      expect(sl<SuperAdminSession>().isSuperAdmin, isFalse);
    });
  });

  // ------------------------------------------------------------------ rules-sec-03
  group('rules-sec-03 (Tenants mapping, create-once)', () {
    test('createBusiness claims an unmapped tenant in the same batch', () async {
      await repoOn(db).createBusiness(acme);
      expect((await db.doc('Tenants/acme-t1').get()).data(), {'businessId': 'acme'});
    });

    test('a tenant mapped to the same business (tool) is not written again; another business is refused', () async {
      await db.doc('Tenants/acme-t1').set({'businessId': 'acme', 'createdBy': 'tool'});
      await repoOn(db).createBusiness(acme);
      expect((await db.doc('Tenants/acme-t1').get()).data(), {'businessId': 'acme', 'createdBy': 'tool'});
      var other = const NewBusiness(businessId: 'other', profile: BusinessProfile(name: 'Other', tenantId: 'acme-t1'), shippingFee: 0);
      await expectLater(repoOn(db).createBusiness(other), throwsA(isA<SuperAdminException>()));
      expect((await db.doc('Businesses/other').get()).exists, isFalse);
    });

    test('a tenant id change claims the new tenant; the project pool writes no mapping', () async {
      await repoOn(db).createBusiness(acme);
      await repoOn(db).updateProfile('acme', const BusinessProfile(name: 'Acme Fashion', tenantId: 'acme-t2',
        contact: ContactInfo(name: 'Asha', email: 'owner@acme.in', phone: '9876543210')));
      expect((await db.doc('Tenants/acme-t2').get()).data(), {'businessId': 'acme'});
      expect((await db.doc('Tenants/acme-t1').get()).data(), {'businessId': 'acme'});
      var pool = const NewBusiness(businessId: 'babli', profile: BusinessProfile(name: 'Babli'), shippingFee: 0);
      await repoOn(db).createBusiness(pool);
      expect((await db.collection('Tenants').get()).docs.map((d) => d.id), unorderedEquals(['acme-t1', 'acme-t2']));
    });

    test('a malformed tenant id is refused before writing', () async {
      expect(BusinessRules.tenantCheck(businessId: 'x', tenantId: 'bad tenant', others: const []).error, isNotNull);
      var bad = const NewBusiness(businessId: 'other', profile: BusinessProfile(name: 'Other', tenantId: '_default'), shippingFee: 0);
      await expectLater(repoOn(db).createBusiness(bad), throwsA(isA<SuperAdminException>()));
    });
  });

  // ------------------------------------------------------------------ rules-sec-06
  group('rules-sec-06 (counter names its payment)', () {
    test('every bump writes lastPayment = the payment created with it', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-01', endDate: '2027-10-31', amount: 100);
      for (var i = 0; i < 2; i++) {
        var receipt = await repo.recordPayment('acme', periodId: p1, amount: 10, mode: 'upi', receivedAt: now);
        var counter = (await db.doc('PlatformCounters/receipt_26-27').get()).data()!;
        var payment = (await db.collection('Businesses/acme/AmcPayments').where('receiptNo', isEqualTo: receipt).get()).docs.single;
        expect(counter, {'next': i + 2, 'lastPayment': payment.reference.path});
      }
    });
  });

  // ---------------------------------------------------- consistency-store-contact-stale
  group('consistency-store-contact-stale', () {
    test('a contact change reaches Settings/store while it still follows the business contact', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      await repo.updateProfile('acme', const BusinessProfile(name: 'Acme Fashion', tenantId: 'acme-t1',
        contact: ContactInfo(name: 'Asha', email: 'help@acme.in', phone: '9000000000')));
      var store = (await db.doc('Businesses/acme/Settings/store').get()).data()!;
      expect(store['contactEmail'], 'help@acme.in');
      expect(store['contactPhone'], '9000000000');
      expect(store['shippingFee'], 79);
      expect(store['updatedBy'], saUid);
    });

    test('a contact the store admin set is kept', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      await db.doc('Businesses/acme/Settings/store').update({'contactEmail': 'shop@acme.in'});
      await repo.updateProfile('acme', const BusinessProfile(name: 'Acme Fashion', tenantId: 'acme-t1',
        contact: ContactInfo(name: 'Asha', email: 'help@acme.in', phone: '9876543210')));
      var store = (await db.doc('Businesses/acme/Settings/store').get()).data()!;
      expect(store['contactEmail'], 'shop@acme.in');
      expect(store['contactPhone'], '9876543210');
    });
  });

  // ------------------------------------------------------- consistency-https-scheme-case
  group('consistency-https-scheme-case', () {
    test('an upper-case scheme is refused like the rules do', () async {
      expect(BusinessRules.optionalHttpsUrl('HTTPS://cdn.x/logo.png'), isNotNull);
      expect(BusinessRules.optionalHttpsUrl('Https://cdn.x/logo.png'), isNotNull);
      expect(BusinessRules.optionalHttpsUrl('https://cdn.x/logo.png'), isNull);
      expect(BusinessRules.optionalHttpsUrl('https://'), isNotNull);
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2026-11-01', endDate: '2027-10-31', amount: 100);
      await expectLater(repo.setPaymentLink('acme', p1, 'HTTPS://rzp.io/l/x'), throwsA(isA<SuperAdminException>()));
    });
  });

  // -------------------------------------------------- coverage-amc-renewal-hides-reminder
  group('coverage-amc-renewal-hides-reminder', () {
    AmcPeriod period(String id, String start, String end, String status) =>
      AmcPeriod(id: id, startDate: start, endDate: end, amount: 1, paymentStatus: status);
    String ? until(List<AmcPeriod> periods) => AmcLogic.coveredUntil<AmcPeriod>(periods,
      endDate: (p) => p.endDate, startDate: (p) => p.startDate, isPaid: (p) => p.paymentStatus == 'paid');

    test('valid through: paid periods and the first period; an unpaid renewal does not count', () {
      expect(until(const []), isNull);
      expect(until([period('a', '2025-12-01', '2026-11-30', 'unpaid')]), '2026-11-30');
      expect(until([period('a', '2025-12-01', '2026-11-30', 'paid'), period('b', '2026-12-01', '2027-11-30', 'unpaid')]), '2026-11-30');
      expect(until([period('a', '2025-12-01', '2026-11-30', 'paid'), period('b', '2026-12-01', '2027-11-30', 'partial')]), '2026-11-30');
      expect(until([period('a', '2025-12-01', '2026-11-30', 'paid'), period('b', '2026-12-01', '2027-11-30', 'paid')]), '2027-11-30');
      // A paid period after a gap year still counts.
      expect(until([period('a', '2024-01-01', '2024-12-31', 'paid'), period('c', '2026-01-01', '2026-12-31', 'paid')]), '2026-12-31');
    });

    test('the dashboard keeps the business on the expiring list until the renewal is paid', () async {
      var repo = repoOn(db);
      await repo.createBusiness(acme);
      var p1 = await repo.createPeriod('acme', startDate: '2025-12-01', endDate: '2026-11-30', amount: 100);
      await repo.recordPayment('acme', periodId: p1, amount: 100, mode: 'upi', receivedAt: now);
      var p2 = await repo.createPeriod('acme', startDate: '2026-12-01', endDate: '2027-11-30', amount: 100);
      var business = BusinessRecord.fromMap('acme', (await db.doc('Businesses/acme').get()).data()!);
      expect(business.amc.currentPeriodId, p2);
      var summary = DashboardSummary.compute([business], now);
      expect(summary.expiring.map((b) => b.id), ['acme']);
      expect(summary.unpaid.map((b) => b.id), ['acme']);
      // After the old end date, still unpaid: expired (the reminders go on).
      var later = DashboardSummary.compute([business], DateTime(2026, 12, 5));
      expect(later.expired.map((b) => b.id), ['acme']);
    });
  });

  // --------------------------------------------- superadmin-reminder-defaults-ignored (mirror)
  group('superadmin-reminder-defaults-ignored (window mirrored for the admin app)', () {
    test('summaries carry the window from the defaults; saving defaults updates every business', () async {
      var repo = repoOn(db);
      await repo.saveDefaults(const PlatformDefaults(reminderDaysBefore: [45, 7]));
      await repo.createBusiness(acme);
      expect((await db.doc('Businesses/acme').get()).data()!['amc']['windowDays'], 45);
      var p1 = await repo.createPeriod('acme', startDate: '2025-12-15', endDate: '2026-12-14', amount: 100);
      var amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['windowDays'], 45);
      expect(amc['state'], 'expiring');    // 38 days left, inside 45
      await repo.saveDefaults(const PlatformDefaults(reminderDaysBefore: [30, 7]));
      amc = (await db.doc('Businesses/acme').get()).data()!['amc'];
      expect(amc['windowDays'], 30);
      expect(amc['state'], 'ok');
      expect(amc['currentPeriodId'], p1);
      expect(BusinessRecord.fromMap('acme', (await db.doc('Businesses/acme').get()).data()!).amc.windowDays, 30);
    });
  });

  // ------------------------------------------------------- coverage-key-message-wrong-flow
  group('coverage-key-message-wrong-flow', () {
    test('the hand-over text points to the sign-in screen, and to email confirmation for a bound key', () {
      var text = ShareLinks.keyMessage(businessName: 'Acme', key: 'AAAA-BBBB', expiresAt: null, platformName: 'P');
      expect(text, contains('on the sign-in screen, tap "Admin? Activate with key"'));
      expect(text, isNot(contains('sign up or sign in, then')));
      var bound = ShareLinks.keyMessage(businessName: 'Acme', key: 'AAAA-BBBB', expiresAt: null, platformName: 'P', boundEmail: 'a@acme.in');
      expect(bound, contains('confirm that address'));
    });
  });

  // ------------------------------------------------- shared footer (store app and Super Admin preview)
  group('PlatformBranding.footer uses BrandingEntity.composeFooter', () {
    test('the preview shows exactly what the store footer shows', () {
      for (var b in const [
        PlatformBranding(),
        PlatformBranding(platformName: 'Acme Cloud', copyrightText: 'Acme 2026', poweredByText: ''),
        PlatformBranding(copyrightText: '©2026 Acme', poweredByText: 'Made by Acme'),
        PlatformBranding(copyrightText: '©'),
        PlatformBranding(copyrightText: 'Acme © 2026'),
      ]) {
        expect(b.footer, BrandingEntity.composeFooter(copyrightText: b.copyrightText, poweredByText: b.poweredByText, platformName: b.platformName));
      }
      expect(const PlatformBranding(copyrightText: '©').footer, 'Powered by Your Platform');
    });
  });
}
