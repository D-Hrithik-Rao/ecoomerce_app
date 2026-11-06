import 'package:babli_fashion/presentation/admin/banners/pages/admin_banner_editor.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_host.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/home/widgets/promo_banners.dart';
import 'package:babli_fashion/presentation/session/blocked_state_view.dart';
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
    expect(find.text('Refresh access'), findsNothing);

    await tester.tap(find.text('Go to the store'));
    await settle(tester);
    expect(find.byType(HomePage), findsOneWidget);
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
