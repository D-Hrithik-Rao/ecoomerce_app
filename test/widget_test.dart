import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/main.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_repositories.dart';
import 'support/test_app.dart';

Future<void> _startApp(WidgetTester tester, {String themeMode = 'light'}) async {
  SharedPreferences.setMockInitialValues({ThemePreferences.storageKey: themeMode});
  var preferences = ThemePreferences(await SharedPreferences.getInstance());
  await tester.pumpWidget(MyApp(themePreferences: preferences));
  // The splash waits 2 seconds before routing.
  await tester.pump(const Duration(seconds: 3));
  await settle(tester);
}

void main() {
  setUpScreenTests();

  testWidgets('starts with the saved theme and shows sign in when signed out', (tester) async {
    await setUpFakeDependencies(loggedIn: false);
    await _startApp(tester, themeMode: 'light');

    var app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.light);
    expect(find.byType(SigninPage), findsOneWidget);
  });

  testWidgets('a signed-in customer goes to the store home', (tester) async {
    await setUpFakeDependencies(loggedIn: true, admin: false);
    await _startApp(tester, themeMode: 'dark');

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);
  });

  testWidgets('a signed-in admin goes to the admin dashboard', (tester) async {
    await setUpFakeDependencies(loggedIn: true, admin: true);
    await _startApp(tester);

    expect(find.byType(AdminShell), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
  });

  testWidgets('an account disabled on the server is signed out with the notice', (tester) async {
    var auth = await setUpFakeDependencies(loggedIn: true);
    auth.session = SessionCheck.disabled;
    await _startApp(tester);

    expect(find.byType(SigninPage), findsOneWidget);
    expect(find.textContaining('deactivated'), findsOneWidget);
    expect(auth.loggedIn, isFalse);
  });

  testWidgets('a revoked or deleted session goes back to sign in', (tester) async {
    var auth = await setUpFakeDependencies(loggedIn: true);
    auth.session = SessionCheck.expired;
    await _startApp(tester);

    expect(find.byType(SigninPage), findsOneWidget);
    expect(find.textContaining('session has ended'), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
  });

  testWidgets('a deactivated account is signed out at startup', (tester) async {
    var auth = await setUpFakeDependencies(loggedIn: true);
    auth.status = AccountStatus.disabled;
    await _startApp(tester);

    expect(find.byType(SigninPage), findsOneWidget);
    expect(find.textContaining('deactivated'), findsOneWidget);
    expect(auth.loggedIn, isFalse);
  });
}
