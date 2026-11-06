import 'package:babli_fashion/presentation/admin/users/pages/admin_user_detail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

/// Spark plan (FUNCTIONS_ENABLED false, the default): no "make admin"
/// control, and deleting an account shows "Available after upgrade".
void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies(admin: true);
  });

  testWidgets('a customer: admin access is read-only and Delete waits for the upgrade', (tester) async {
    await pumpScreen(tester, AdminUserDetailPage(user: SampleData.adminUsers[1]),
      mode: ThemeMode.light, name: 'admin/user_detail_spark', size: const Size(390, 2400));

    expect(find.text('Admin access'), findsOneWidget);
    expect(find.textContaining('Admins are added only with an admin key'), findsOneWidget);
    expect(find.text('Grant admin access'), findsNothing);
    expect(find.text('Revoke admin access'), findsNothing);

    expect(find.text('Available after upgrade.'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Delete account'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
