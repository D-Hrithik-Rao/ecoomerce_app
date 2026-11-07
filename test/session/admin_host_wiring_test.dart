import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/presentation/admin/banners/pages/admin_banner_editor.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_host.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/home/widgets/promo_banners.dart';
import 'package:babli_fashion/presentation/session/blocked_state_view.dart';
import 'package:babli_fashion/presentation/session/session_blocked_page.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

void main() {
  setUpScreenTests();

  test('without a registered host the kit uses safe defaults', () async {
    await sl.reset();
    var host = AdminHost.current;
    expect(host.openStore, isNull);
    expect(host.bannerPreview, isNull);
  });

  testWidgets('a customer opening the dashboard sees the access screen and can go to the store', (tester) async {
    await setUpFakeDependencies(admin: false);
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, name: 'admin/access_denied');

    expect(find.byType(BlockedStateView), findsOneWidget);
    expect(find.text('Admin access required'), findsOneWidget);
    // e.g. right after a key activation whose role read timed out.
    expect(find.text('Refresh access'), findsOneWidget);

    await tester.tap(find.text('Go to the store'));
    await settle(tester);
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('an admin of a locked business gets the locked page with the reason', (tester) async {
    var auth = await setUpFakeDependencies(admin: true);
    auth.session = SessionCheck.adminLocked;
    var branding = FakeBrandingRepository(lockReason: 'AMC unpaid');
    sl.registerSingleton<BrandingRepository>(branding);
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, name: 'admin/locked_in_guard');
    expect(find.text(SessionBlockedPage.adminLockedTitle), findsOneWidget);
    expect(find.textContaining('AMC unpaid'), findsOneWidget);
  });

  testWidgets('"Go to the store" for a locked admin while the store is locked for everyone', (tester) async {
    // The generic view (e.g. after a timed-out read), then the session
    // resolves to adminLocked: the unavailable page, not the shop.
    var auth = await setUpFakeDependencies(admin: false);
    sl.registerSingleton<BrandingRepository>(FakeBrandingRepository(storeClosed: true));
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, name: 'admin/locked_go_to_store');
    auth.session = SessionCheck.adminLocked;
    await tester.tap(find.text('Go to the store'));
    await settle(tester);
    expect(find.byType(HomePage), findsNothing);
    expect(find.text(SessionBlockedPage.storeUnavailableTitle), findsOneWidget);
  });

  testWidgets('signing out of a store locked for everyone shows the unavailable page', (tester) async {
    var auth = await setUpFakeDependencies(admin: false);
    sl.registerSingleton<BrandingRepository>(FakeBrandingRepository(storeClosed: true));
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.dark, name: 'admin/sign_out_closed_store');
    await tester.tap(find.text('Sign in with another account'));
    await settle(tester);
    expect(auth.loggedIn, isFalse);
    expect(find.byType(SigninPage), findsNothing);
    expect(find.text(SessionBlockedPage.storeUnavailableTitle), findsOneWidget);
    // "Sign in" there still opens the sign-in screen.
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.byType(SigninPage), findsOneWidget);
  });

  testWidgets('"Sign in with another account" signs out', (tester) async {
    var auth = await setUpFakeDependencies(admin: false);
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.dark, name: 'admin/access_denied_sign_out');

    await tester.tap(find.text('Sign in with another account'));
    await settle(tester);
    expect(auth.loggedIn, isFalse);
    expect(find.byType(SigninPage), findsOneWidget);
  });

  testWidgets('"View store" in the account menu opens the shop', (tester) async {
    await setUpFakeDependencies(admin: true);
    await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, name: 'admin/view_store');

    await tester.tap(find.byTooltip('Account').first);
    await settle(tester);
    await tester.tap(find.text('View store'));
    await settle(tester);
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('the banner editor previews with the store banner card', (tester) async {
    await setUpFakeDependencies();
    await pumpScreen(tester, AdminBannerEditorPage(banner: SampleData.banners.first),
      mode: ThemeMode.light, name: 'admin/banner_editor_preview');
    expect(find.byType(BannerCard), findsOneWidget);
  });
}
