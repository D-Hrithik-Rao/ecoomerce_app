import 'package:babli_fashion/core/configs/app_flags.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/core/tenant/auth_tenant_configurator.dart';
import 'package:babli_fashion/core/tenant/business_context.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fails the test on any use: proves the default configuration never
/// touches Firebase Authentication.
class _UntouchableAuth extends Fake implements FirebaseAuth {}

/// Records the tenant it is given.
class _RecordingAuth extends Fake implements FirebaseAuth {
  String ? tenant;

  @override
  set tenantId(String ? value) => tenant = value;
}

class _FakeTenantConfigurator implements AuthTenantConfigurator {
  int calls = 0;

  @override
  Future<void> configure() async => calls++;
}

void main() {
  group('BusinessContext', () {
    test('defaults: business babli in the project-level pool', () {
      const context = BusinessContext.fromEnvironment();
      expect(context.businessId, 'babli');
      expect(context.tenantId, '');
      expect(context.hasTenant, isFalse);
    });

    test('equality and tenant flag', () {
      expect(const BusinessContext(businessId: 'acme', tenantId: 't1'),
        const BusinessContext(businessId: 'acme', tenantId: 't1'));
      expect(const BusinessContext(businessId: 'acme', tenantId: 't1').hasTenant, isTrue);
    });
  });

  test('AppFlags: Cloud Functions are off by default (Spark plan)', () {
    expect(const AppFlags.fromEnvironment().functionsEnabled, isFalse);
    expect(const AppFlags().functionsEnabled, isFalse);
  });

  group('AuthTenantConfigurator', () {
    test("does nothing with the default tenant ''", () async {
      var configurator = FirebaseAuthTenantConfigurator(
        const BusinessContext.fromEnvironment(),
        auth: _UntouchableAuth(),
      );
      await expectLater(configurator.configure(), completes);
    });

    test('creating it without a tenant never reads FirebaseAuth.instance', () async {
      // No Firebase app is initialized in unit tests.
      var configurator = FirebaseAuthTenantConfigurator(const BusinessContext(businessId: 'babli'));
      await expectLater(configurator.configure(), completes);
    });

    test('sets the tenant when TENANT_ID is given', () async {
      var auth = _RecordingAuth();
      await FirebaseAuthTenantConfigurator(
        const BusinessContext(businessId: 'acme', tenantId: 'acme-x1'),
        auth: auth,
      ).configure();
      expect(auth.tenant, 'acme-x1');
    });
  });

  group('registration', () {
    tearDown(sl.reset);

    test('core values are registered and agree with each other', () async {
      await sl.reset();
      await initializeDependencies();
      expect(sl<BusinessContext>(), const BusinessContext.fromEnvironment());
      expect(sl<FirestorePaths>().context, sl<BusinessContext>());
      expect(sl<AppFlags>().functionsEnabled, isFalse);
      expect(sl<AuthTenantConfigurator>(), isA<FirebaseAuthTenantConfigurator>());
    });

    test('tests can replace the tenant configurator', () async {
      await sl.reset();
      await initializeDependencies();
      sl.allowReassignment = true;
      var fake = _FakeTenantConfigurator();
      sl.registerSingleton<AuthTenantConfigurator>(fake);
      await sl<AuthTenantConfigurator>().configure();
      expect(fake.calls, 1);
    });
  });
}
