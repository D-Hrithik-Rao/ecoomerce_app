import 'package:firebase_auth/firebase_auth.dart';

import 'business_context.dart';

/// Points Firebase Authentication at the business's tenant. main.dart calls
/// [configure] once, after Firebase.initializeApp and before any auth use.
/// With the default `TENANT_ID` (`''`, the project-level pool) it does
/// nothing. Tests replace it with a fake.
abstract class AuthTenantConfigurator {
  Future<void> configure();
}

class FirebaseAuthTenantConfigurator implements AuthTenantConfigurator {
  final BusinessContext _context;
  final FirebaseAuth ? _auth;

  /// [auth] defaults to `FirebaseAuth.instance`, read only when a tenant is
  /// set, so creating this never touches Firebase.
  FirebaseAuthTenantConfigurator(this._context, {FirebaseAuth ? auth}) : _auth = auth;

  @override
  Future<void> configure() async {
    if (!_context.hasTenant) return;
    (_auth ?? FirebaseAuth.instance).tenantId = _context.tenantId;
  }
}
