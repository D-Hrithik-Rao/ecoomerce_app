import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/session/session_blocked_page.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/test_app.dart';

FakeBrandingRepository _branding() => sl<BrandingRepository>() as FakeBrandingRepository;

void main() {
  const resolver = SessionResolver();

  group('before sign-in', () {
    test('a store locked for everyone is unavailable to signed-out visitors', () async {
      await setUpFakeDependencies(loggedIn: false);
      _branding().storeClosed = true;
      var resolution = await resolver.resolve();
      expect(resolution, const SessionResolution(SessionRole.storeUnavailable, hadSession: false));

      var page = resolver.destinationForResolution(resolution);
      expect(page, isA<SessionBlockedPage>());
      expect((page as SessionBlockedPage).signedIn, isFalse);
      expect(resolver.noticeFor(resolution), isNull);

      var state = SplashResolved.of(resolution);
      expect(state, isA<StoreUnavailable>());
      expect(state.resolution, resolution);
    });

    test('an open store (or an unreadable profile) goes to sign in', () async {
      await setUpFakeDependencies(loggedIn: false);
      expect(await resolver.resolve(), const SessionResolution(SessionRole.signedOut, hadSession: false));
      var failing = SessionResolver(isLoggedIn: () async => false, isStoreClosed: () async => throw StateError('offline'));
      expect((await failing.resolve()).role, SessionRole.signedOut);
    });
  });

  group('blocked pages', () {
    setUpScreenTests();

    testWidgets('signed-out visitors see the unavailable page without "Sign out"', (tester) async {
      await setUpFakeDependencies(loggedIn: false);
      _branding().storeClosed = true;
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.storeUnavailable, signedIn: false),
        mode: ThemeMode.light, name: 'session/store_unavailable_signed_out');

      expect(find.text('Store temporarily unavailable'), findsOneWidget);
      expect(find.text('Refresh access'), findsOneWidget);
      expect(find.text('Sign out'), findsNothing);
      // Admins can still sign in to learn why their access is locked.
      expect(find.text('Sign in'), findsOneWidget);

      // The Super Admin unlocked the store.
      _branding().storeClosed = false;
      await tester.tap(find.text('Refresh access'));
      await settle(tester);
      expect(find.byType(SigninPage), findsOneWidget);
    });

    testWidgets('"Sign in" on the unavailable page opens sign in', (tester) async {
      await setUpFakeDependencies(loggedIn: false);
      _branding().storeClosed = true;
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.storeUnavailable, signedIn: false),
        mode: ThemeMode.dark, name: 'session/store_unavailable_sign_in');
      await tester.tap(find.text('Sign in'));
      await settle(tester);
      expect(find.byType(SigninPage), findsOneWidget);
    });

    testWidgets('a locked admin is told to contact platform support, with the reason', (tester) async {
      var auth = await setUpFakeDependencies(admin: true);
      auth.session = SessionCheck.adminLocked;
      var branding = _branding()
        ..lockReason = 'AMC payment overdue'
        ..branding = const BrandingEntity(platformName: 'ShopKit', supportEmail: 'help@shopkit.test');
      await pumpScreen(
        tester,
        BlocProvider(
          create: (context) => BrandingCubit(repository: branding)..load(),
          child: const SessionBlockedPage(role: SessionRole.adminLocked),
        ),
        mode: ThemeMode.dark,
        name: 'session/admin_locked_reason',
      );

      expect(find.text('Admin account locked'), findsOneWidget);
      expect(find.textContaining('Your admin account is locked. Contact help@shopkit.test.'), findsOneWidget);
      expect(find.textContaining('Reason: AMC payment overdue'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });

    testWidgets('without a readable reason or support contact the message stays generic', (tester) async {
      await setUpFakeDependencies(admin: true);
      await pumpScreen(tester, const SessionBlockedPage(role: SessionRole.adminLocked),
        mode: ThemeMode.light, name: 'session/admin_locked_generic');
      expect(find.text('Your admin account is locked. Contact your platform provider.'), findsOneWidget);
    });
  });

  group('after sign-up', () {
    setUpScreenTests();

    Future<void> signUp(WidgetTester tester) async {
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => resolver.afterSignUp(context), child: const Text('Finish')),
            ),
          ),
        ),
        mode: ThemeMode.light,
        name: 'session/after_sign_up',
      );
      await tester.tap(find.text('Finish'));
      await settle(tester);
    }

    testWidgets('a new shopper goes to the shop', (tester) async {
      await setUpFakeDependencies();
      await signUp(tester);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('the session is resolved: a store locked for everyone shows its page', (tester) async {
      var auth = await setUpFakeDependencies();
      auth.session = SessionCheck.storeUnavailable;
      await signUp(tester);
      expect(find.byType(HomePage), findsNothing);
      expect(find.text('Store temporarily unavailable'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });
  });
}
