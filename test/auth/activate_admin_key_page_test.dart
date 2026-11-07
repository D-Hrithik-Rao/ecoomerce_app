import 'dart:async';

import 'package:babli_fashion/data/auth/models/admin_key_activation_req.dart';
import 'package:babli_fashion/domain/auth/entity/admin_key.dart';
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
/// With [bound], the first attempt asks for the email verification and
/// Continue succeeds once [verified] is set.
class _FakeAdminKeyRepository extends AdminKeyRepository {
  final FakeAuthRepository auth;
  String ? error;
  bool bound = false;
  bool verified = false;
  bool cancelled = false;
  int resent = 0;
  Completer<void> ? gate;
  final List<AdminKeyActivationReq> requests = [];

  _FakeAdminKeyRepository(this.auth);

  @override
  Future<Either<String, AdminKeyActivation>> activate(AdminKeyActivationReq request) async {
    requests.add(request);
    if (gate != null) await gate!.future;
    if (error != null) return Left(error!);
    if (bound && !verified) return const Right(AdminKeyActivation.verificationSent);
    auth.admin = true;
    return const Right(AdminKeyActivation.activated);
  }

  @override
  Future<Either<String, AdminKeyActivation>> continueAfterVerification(AdminKeyActivationReq request) async {
    if (!verified) return const Right(AdminKeyActivation.stillUnverified);
    auth.admin = true;
    return const Right(AdminKeyActivation.activated);
  }

  @override
  Future<Either<String, String>> resendVerificationEmail() async {
    resent++;
    return const Right('Verification email sent again.');
  }

  @override
  Future<void> cancel() async => cancelled = true;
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

  test('closing the screen while a request runs drops its result (no emit after close)', () async {
    var keys = await _setUp();
    keys.gate = Completer<void>();
    var cubit = ActivateAdminKeyCubit();
    var submitting = cubit.submit(const AdminKeyActivationReq(key: 'K', name: 'N', email: 'e@x.in', password: 'p'));
    await cubit.close();
    keys.gate!.complete();
    await expectLater(submitting, completes);
  });

  test('a key bound to an unverified email waits for the verification', () async {
    var keys = await _setUp();
    keys.bound = true;
    var cubit = ActivateAdminKeyCubit();
    await cubit.submit(const AdminKeyActivationReq(key: 'K', name: 'N', email: ' e@x.in ', password: 'p'));
    expect(cubit.state.verifyEmail, 'e@x.in');
    expect(cubit.state.role, isNull);

    await cubit.continueAfterVerification();
    expect(cubit.state.verifying, isTrue);
    expect(cubit.state.error, contains("isn't verified yet"));

    await cubit.resendVerificationEmail();
    expect(keys.resent, 1);
    expect(cubit.state.info, 'Verification email sent again.');

    keys.verified = true;
    await cubit.continueAfterVerification();
    expect(cubit.state.role, SessionRole.admin);
    expect(cubit.state.verifying, isFalse);
  });

  testWidgets('the verification step continues to the dashboard, or cancels back to the form', (tester) async {
    var keys = await _setUp();
    keys.bound = true;
    await pumpScreen(tester, const ActivateAdminKeyPage(), mode: ThemeMode.light, name: 'auth/activate_admin_key_verify');
    await _fill(tester);
    await tester.tap(find.text('Activate'));
    await settle(tester);
    expect(find.byKey(const ValueKey('verify-email-step')), findsOneWidget);
    expect(find.textContaining('ravi@babli.test'), findsWidgets);

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(keys.cancelled, isTrue);
    expect(find.text('Activate admin access'), findsOneWidget);

    await tester.tap(find.text('Activate'));
    await settle(tester);
    keys.verified = true;
    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(find.byType(AdminShell), findsOneWidget);
  });
}
