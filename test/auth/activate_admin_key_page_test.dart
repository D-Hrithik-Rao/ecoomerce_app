import 'package:babli_fashion/data/auth/models/admin_key_activation_req.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/repository/admin_key_repository.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/bloc/activate_admin_key_cubit.dart';
import 'package:babli_fashion/presentation/auth/pages/activate_admin_key.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/test_app.dart';

/// Activates by making the fake session an admin one, or fails with [error].
class _FakeAdminKeyRepository extends AdminKeyRepository {
  final FakeAuthRepository auth;
  String ? error;
  final List<AdminKeyActivationReq> requests = [];

  _FakeAdminKeyRepository(this.auth);

  @override
  Future<Either<String, String>> activate(AdminKeyActivationReq request) async {
    requests.add(request);
    if (error != null) return Left(error!);
    auth.admin = true;
    return const Right('Admin access activated.');
  }
}

Future<_FakeAdminKeyRepository> _setUp() async {
  var auth = await setUpFakeDependencies(loggedIn: true);
  var keys = _FakeAdminKeyRepository(auth);
  sl.registerSingleton<AdminKeyRepository>(keys);
  return keys;
}

Future<void> _fill(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('admin-key-field')), 'bbl7-k9q2-mxd4-tpra');
  await tester.enterText(find.byKey(const ValueKey('admin-name-field')), 'Ravi Kumar');
  await tester.enterText(find.byKey(const ValueKey('admin-email-field')), 'ravi@babli.test');
  await tester.enterText(find.byKey(const ValueKey('admin-password-field')), 'secret1');
}

void main() {
  setUpScreenTests();

  test('the cubit activates and resolves the session to the admin role', () async {
    var keys = await _setUp();
    var cubit = ActivateAdminKeyCubit();
    await cubit.submit(const AdminKeyActivationReq(key: 'K', name: 'N', email: 'e@x.in', password: 'p'));
    expect(cubit.state.role, SessionRole.admin);
    expect(cubit.state.error, isNull);

    keys.error = 'This key has already been used.';
    await cubit.submit(const AdminKeyActivationReq(key: 'K', name: 'N', email: 'e@x.in', password: 'p'));
    expect(cubit.state.error, 'This key has already been used.');
    expect(cubit.state.role, isNull);
  });

  testWidgets('sign in links to the key activation', (tester) async {
    await _setUp();
    await pumpScreen(tester, SigninPage(), mode: ThemeMode.light, name: 'auth/signin_with_key_link');
    await tester.tap(find.text('Admin? Activate with key'));
    await settle(tester);
    expect(find.byType(ActivateAdminKeyPage), findsOneWidget);
    expect(find.text('Activate admin access'), findsOneWidget);
  });

  testWidgets('a valid key opens the admin dashboard', (tester) async {
    var keys = await _setUp();
    await pumpScreen(tester, const ActivateAdminKeyPage(), mode: ThemeMode.dark, name: 'auth/activate_admin_key');
    await _fill(tester);
    await tester.tap(find.text('Activate'));
    await settle(tester);

    expect(keys.requests.single.key, 'BBL7-K9Q2-MXD4-TPRA');
    expect(keys.requests.single.name, 'Ravi Kumar');
    expect(find.byType(AdminShell), findsOneWidget);
  });

  testWidgets('a refused key is explained on the form', (tester) async {
    var keys = await _setUp();
    keys.error = 'This key has expired. Ask your platform provider for a new key.';
    await pumpScreen(tester, const ActivateAdminKeyPage(), mode: ThemeMode.light, name: 'auth/activate_admin_key_error',
      interact: (tester) async {
        await _fill(tester);
        await tester.tap(find.text('Activate'));
      });

    expect(find.text('This key has expired. Ask your platform provider for a new key.'), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);
  });
}
