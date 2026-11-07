import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/data/super_admin/super_admin_auth_service.dart';
import 'package:babli_fashion/presentation/super_admin/session/super_admin_session.dart';
import 'package:babli_fashion/presentation/super_admin/super_admin_app.dart';
import 'package:babli_fashion/presentation/super_admin/super_admin_router.dart';
import 'package:babli_fashion/super_admin_service_locator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> seedBusiness(FakeFirebaseFirestore db, String bid, {String status = 'active'}) async {
  await db.doc('Businesses/$bid').set({
    'businessId': bid,
    'name': 'Acme Fashion',
    'tenantId': 'acme-t1',
    'status': status,
    'lockMode': '',
    'lockReason': '',
    'amc': {'currentPeriodId': '', 'endDate': '', 'paymentStatus': '', 'state': 'none'},
    'contact': {'name': 'Asha', 'email': 'owner@acme.in', 'phone': '9876543210'},
  });
  await db.doc('Businesses/$bid/Public/profile').set({'name': 'Acme Fashion', 'status': status, 'lockMode': ''});
}

/// Pumps a few frames so Firestore fakes and redirects settle (progress
/// indicators never "settle", so pumpAndSettle is not used).
Future<void> settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Scrolls [finder] into view, then taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

/// Scrolls [finder] into view, then types [text] into it.
Future<void> enterVisible(WidgetTester tester, Finder finder, String text) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.enterText(finder, text);
  await tester.pump();
}

/// Registers the Super Admin dependencies with fakes and pumps the app.
Future<void> pumpApp(
  WidgetTester tester, {
  required FakeFirebaseFirestore db,
  required MockFirebaseAuth auth,
  String initialLocation = SuperAdminRoutes.dashboard,
  Size size = const Size(1400, 1000),
  ThemeMode themeMode = ThemeMode.light,
  SuperAdminAuthService ? authService,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await initializeSuperAdminDependencies(firestore: db, auth: auth, authService: authService);
  SharedPreferences.setMockInitialValues({ThemePreferences.storageKey: themeMode.name});
  var prefs = ThemePreferences(await SharedPreferences.getInstance());
  await tester.pumpWidget(SuperAdminApp(
    session: sl<SuperAdminSession>(),
    themePreferences: prefs,
    initialLocation: initialLocation,
  ));
  await settle(tester);
}
