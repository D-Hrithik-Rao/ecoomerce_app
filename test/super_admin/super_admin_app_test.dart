import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/logic/licence_key.dart';
import 'package:babli_fashion/presentation/super_admin/session/super_admin_session.dart';
import 'package:babli_fashion/presentation/super_admin/super_admin_router.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sa_test_support.dart';

void main() {
  setUp(() async {
    await sl.reset();
  });

  group('superAdminRedirect (route guard)', () {
    Uri u(String s) => Uri.parse(s);

    test('waits on /loading while resolving and remembers the target', () {
      expect(superAdminRedirect(SuperAdminStatus.initializing, u('/businesses/acme')), '/loading?from=%2Fbusinesses%2Facme');
      expect(superAdminRedirect(SuperAdminStatus.checking, u('/loading?from=x')), isNull);
      expect(superAdminRedirect(SuperAdminStatus.checking, u('/login')), '/loading');
    });

    test('signed out or refused accounts only reach /login (remembering the page)', () {
      for (var path in ['/businesses', '/businesses/acme?tab=keys', '/settings', '/activity']) {
        for (var status in [SuperAdminStatus.signedOut, SuperAdminStatus.checkFailed]) {
          expect(superAdminRedirect(status, u(path)), '/login?from=${Uri.encodeComponent(path)}', reason: '$status $path');
        }
      }
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/')), '/login');
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/loading')), '/login');
      expect(superAdminRedirect(SuperAdminStatus.signedOut, u('/login')), isNull);
      expect(superAdminRedirect(SuperAdminStatus.checkFailed, u('/login?from=%2Fsettings')), isNull);
    });

    test('a Super Admin leaves /login and /loading for the remembered page', () {
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/login')), '/');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/loading?from=%2Fbusinesses%2Facme')), '/businesses/acme');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/loading?from=https://evil.example')), '/');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/loading?from=//evil.example')), '/');
      expect(superAdminRedirect(SuperAdminStatus.superAdmin, u('/settings')), isNull);
    });
  });

  group('session and guard in the app', () {
    testWidgets('an account without a PlatformAdmins record is refused and signed out', (tester) async {
      var db = FakeFirebaseFirestore();
      await seedBusiness(db, 'acme');
      var auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'shopper-1', email: 'shopper@x.in'));
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses');

      expect(find.byKey(const ValueKey('not-super-admin')), findsOneWidget);
      expect(find.text('Not a Super Admin'), findsOneWidget);
      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      expect(find.text('Acme Fashion'), findsNothing);
      expect(auth.currentUser, isNull);
      expect(sl<SuperAdminSession>().isSuperAdmin, isFalse);
    });

    testWidgets('an inactive PlatformAdmins record is refused', (tester) async {
      var db = FakeFirebaseFirestore();
      await db.doc('PlatformAdmins/old-1').set({'active': false, 'email': 'old@platform.in'});
      var auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'old-1'));
      await pumpApp(tester, db: db, auth: auth);
      expect(find.text('Not a Super Admin'), findsOneWidget);
      expect(auth.currentUser, isNull);
    });

    testWidgets('signing in as an active Super Admin opens the dashboard with computed counts', (tester) async {
      var db = FakeFirebaseFirestore();
      await db.doc('PlatformAdmins/sa-1').set({'active': true, 'email': 'boss@platform.in'});
      await seedBusiness(db, 'acme');
      await seedBusiness(db, 'beta', status: 'locked');
      var auth = MockFirebaseAuth(mockUser: MockUser(uid: 'sa-1', email: 'boss@platform.in'));
      await pumpApp(tester, db: db, auth: auth);

      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('login-email')), 'boss@platform.in');
      await tester.enterText(find.byKey(const ValueKey('login-password')), 'secret');
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await settle(tester);

      expect(sl<SuperAdminSession>().isSuperAdmin, isTrue);
      expect(find.text('Dashboard'), findsWidgets);
      expect(find.text('Businesses'), findsWidgets);
      expect(find.text('Locked'), findsWidgets);
      // Footer with the default platform branding.
      expect(find.textContaining('Powered by Your Platform'), findsOneWidget);
    });
  });

  group('business screens', () {
    late FakeFirebaseFirestore db;
    late MockFirebaseAuth auth;

    setUp(() async {
      db = FakeFirebaseFirestore();
      await db.doc('PlatformAdmins/sa-1').set({'active': true});
      await seedBusiness(db, 'acme');
      auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'sa-1', email: 'boss@platform.in'));
    });

    testWidgets('Lock writes the business and Public/profile', (tester) async {
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme');
      expect(find.text('Profile & branding'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lock-business')));
      await settle(tester);
      expect(find.text('Lock business'), findsOneWidget);
      // Lock stays disabled until a reason is typed.
      var lockButton = tester.widget<FilledButton>(find.byKey(const ValueKey('lock-confirm')));
      expect(lockButton.onPressed, isNull);
      await tester.tap(find.text('Admin panel and store'));
      await tester.enterText(find.byKey(const ValueKey('lock-reason')), 'AMC unpaid');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('lock-confirm')));
      await settle(tester);

      var b = (await db.doc('Businesses/acme').get()).data()!;
      var p = (await db.doc('Businesses/acme/Public/profile').get()).data()!;
      expect([b['status'], b['lockMode'], b['lockReason']], ['locked', 'all', 'AMC unpaid']);
      expect([p['status'], p['lockMode']], ['locked', 'all']);
      expect(find.byKey(const ValueKey('unlock-business')), findsOneWidget);
    });

    testWidgets('Generate key shows the key once and stores only its hash', (tester) async {
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses/acme?tab=keys');
      await tester.enterText(find.byKey(const ValueKey('key-label')), 'Owner');
      await tester.tap(find.byKey(const ValueKey('generate-key')));
      await settle(tester, 20);

      expect(find.text('Licence key generated'), findsOneWidget);
      var shown = find.descendant(of: find.byKey(const ValueKey('generated-key')), matching: find.byType(SelectableText));
      var key = tester.widget<SelectableText>(shown).data!;
      expect(LicenceKey.isWellFormed(key), isTrue);

      var stored = await db.doc('Businesses/acme/AdminKeys/${LicenceKey.hashOf(key)}').get();
      expect(stored.exists, isTrue);
      expect(stored.data()!['label'], 'Owner');
      expect(stored.data()!['last4'], LicenceKey.normalise(key).substring(12));

      await tester.tap(find.byKey(const ValueKey('key-dialog-done')));
      await settle(tester);
      expect(find.text('Licence key generated'), findsNothing);
      expect(find.text('••••-${LicenceKey.normalise(key).substring(12)}'), findsOneWidget);
    });

    testWidgets('narrow screens use cards and the bottom navigation', (tester) async {
      await pumpApp(tester, db: db, auth: auth, initialLocation: '/businesses', size: const Size(400, 860));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(DataTable), findsNothing);
      expect(find.text('Acme Fashion'), findsOneWidget);
    });
  });
}
