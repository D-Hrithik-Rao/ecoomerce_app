import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/session/blocked_state_view.dart';
import 'package:babli_fashion/presentation/session/session_blocked_page.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/test_app.dart';

void main() {
  const resolver = SessionResolver();

  group('resolve', () {
    Future<SessionResolution> resolveWith({
      bool loggedIn = true,
      bool admin = false,
      SessionCheck ? session,
      AccountStatus status = AccountStatus.active,
    }) async {
      var auth = await setUpFakeDependencies(loggedIn: loggedIn, admin: admin);
      auth.session = session;
      auth.status = status;
      return resolver.resolve();
    }

    test('nobody signed in: sign in, no stored session', () async {
      expect(await resolveWith(loggedIn: false), const SessionResolution(SessionRole.signedOut, hadSession: false));
    });

    test('customer and admin', () async {
      expect((await resolveWith()).role, SessionRole.customer);
      expect((await resolveWith(admin: true)).role, SessionRole.admin);
    });

    test('a disabled account is signed out', () async {
      var auth = await setUpFakeDependencies();
      auth.session = SessionCheck.disabled;
      expect(await resolver.resolve(), const SessionResolution(SessionRole.disabled));
      expect(auth.loggedIn, isFalse);
    });

    test('a deactivated or deleted profile is signed out', () async {
      expect((await resolveWith(status: AccountStatus.disabled)).role, SessionRole.disabled);
      expect((await resolveWith(status: AccountStatus.deleted)).role, SessionRole.disabled);
    });

    test('an expired session ends with a stored session', () async {
      expect(await resolveWith(session: SessionCheck.expired), const SessionResolution(SessionRole.signedOut));
    });

    test('blocked states keep the session for "Refresh access"', () async {
      for (var entry in {
        SessionCheck.superAdminInStoreApp: SessionRole.superAdminInStoreApp,
        SessionCheck.adminLocked: SessionRole.adminLocked,
        SessionCheck.storeUnavailable: SessionRole.storeUnavailable,
      }.entries) {
        var auth = await setUpFakeDependencies();
        auth.session = entry.key;
        expect((await resolver.resolve()).role, entry.value);
        expect(auth.loggedIn, isTrue);
      }
    });

    test('role checks can be plugged in (document-based roles later)', () async {
      var plugged = SessionResolver(
        isLoggedIn: () async => true,
        resolveRole: () async => SessionRole.adminLocked,
      );
      expect((await plugged.resolve()).role, SessionRole.adminLocked);
      var signedOut = SessionResolver(isLoggedIn: () async => false, resolveRole: () => fail('not called'));
      expect((await signedOut.resolve()).hadSession, isFalse);
    });
  });

  test('every role has a screen', () {
    expect(resolver.destinationFor(SessionRole.customer), isA<HomePage>());
    expect(resolver.destinationFor(SessionRole.admin), isA<AdminShell>());
    expect(resolver.destinationFor(SessionRole.signedOut), isA<SigninPage>());
    expect(resolver.destinationFor(SessionRole.disabled), isA<SigninPage>());
    for (var role in [SessionRole.superAdminInStoreApp, SessionRole.adminLocked, SessionRole.storeUnavailable]) {
      var page = resolver.destinationFor(role);
      expect(page, isA<SessionBlockedPage>());
      expect((page as SessionBlockedPage).role, role);
    }
  });

  test('notices only for a stored session that ended', () {
    expect(resolver.noticeFor(const SessionResolution(SessionRole.disabled)), SessionResolver.deactivatedNotice);
    expect(resolver.noticeFor(const SessionResolution(SessionRole.signedOut)), SessionResolver.sessionEndedNotice);
    expect(resolver.noticeFor(const SessionResolution(SessionRole.signedOut, hadSession: false)), isNull);
    for (var role in [SessionRole.customer, SessionRole.admin, SessionRole.adminLocked]) {
      expect(resolver.noticeFor(SessionResolution(role)), isNull);
    }
  });

  test('splash states round-trip every resolution', () {
    var cases = {
      const SessionResolution(SessionRole.customer): Authenticated,
      const SessionResolution(SessionRole.admin): AdminAuthenticated,
      const SessionResolution(SessionRole.signedOut, hadSession: false): UnAuthenticated,
      const SessionResolution(SessionRole.signedOut): SessionExpired,
      const SessionResolution(SessionRole.disabled): AccountDisabled,
      const SessionResolution(SessionRole.superAdminInStoreApp): SuperAdminInStoreApp,
      const SessionResolution(SessionRole.adminLocked): AdminLocked,
      const SessionResolution(SessionRole.storeUnavailable): StoreUnavailable,
    };
    expect(cases.length, SessionRole.values.length + 1);
    cases.forEach((resolution, type) {
      var state = SplashResolved.of(resolution);
      expect(state.runtimeType, type);
      expect(state.resolution, resolution);
    });
  });

  group('blocked screen', () {
    setUpScreenTests();

    testWidgets('"Refresh access" resolves again and opens the new destination', (tester) async {
      var auth = await setUpFakeDependencies();
      auth.session = SessionCheck.adminLocked;
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.adminLocked),
        mode: ThemeMode.light, name: 'session/admin_locked');

      expect(find.byType(BlockedStateView), findsOneWidget);
      expect(find.text(SessionBlockedPage.adminLockedTitle), findsOneWidget);

      // The Super Admin unlocked the business.
      auth.session = null;
      await tester.tap(find.text('Refresh access'));
      await settle(tester);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('"Sign out" signs out and opens sign in', (tester) async {
      var auth = await setUpFakeDependencies();
      auth.session = SessionCheck.storeUnavailable;
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.storeUnavailable),
        mode: ThemeMode.dark, name: 'session/store_unavailable');

      expect(find.text(SessionBlockedPage.storeUnavailableTitle), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await settle(tester);
      expect(auth.loggedIn, isFalse);
      expect(find.byType(SigninPage), findsOneWidget);
    });

    testWidgets('a Super Admin in the store app is told to use the Super Admin app', (tester) async {
      await setUpFakeDependencies();
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.superAdminInStoreApp),
        mode: ThemeMode.light, name: 'session/super_admin_in_store');
      expect(find.text('Use the Super Admin app'), findsOneWidget);
      expect(find.text('Refresh access'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });
  });
}
