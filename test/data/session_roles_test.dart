import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/core/tenant/business_context.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// A user whose token refresh is rejected with [code].
// ignore: must_be_immutable
class _RejectedUser extends MockUser {
  final String code;
  _RejectedUser(this.code) : super(uid: 'u1', email: 'u1@babli.test');

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async {
    throw FirebaseAuthException(code: code);
  }
}

/// Sign-up fails in Firebase Authentication with [code].
class _FailingSignupAuth extends MockFirebaseAuth {
  final String code;
  _FailingSignupAuth(this.code);

  @override
  Future<UserCredential> createUserWithEmailAndPassword({required String email, required String password}) async {
    throw FirebaseAuthException(code: code);
  }
}

/// A user signed in to [tenant] (null: the project pool).
// ignore: must_be_immutable
class _TenantUser extends MockUser {
  final String ? tenant;
  _TenantUser(this.tenant) : super(uid: 'u1', email: 'u1@babli.test');

  @override
  String ? get tenantId => tenant;
}

const _denyAll = '''
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /{document=**} {
      allow read, write: if false;
    }
  }
}
''';

/// Roles come from documents (MULTI_BUSINESS_SPEC.md §0); claims are ignored.
void main() {
  const uid = 'u1';
  const user = 'Businesses/babli/Users/$uid';
  const profile = 'Businesses/babli/Public/profile';
  late FakeFirebaseFirestore db;

  AuthFirebaseServiceImpl serviceFor({MockUser ? mockUser}) {
    return AuthFirebaseServiceImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: mockUser ?? MockUser(uid: uid, email: 'u1@babli.test')),
    );
  }

  setUp(() async {
    db = FakeFirebaseFirestore();
    await db.doc(user).set({'userId': uid, 'firstName': 'Asha'});
    await db.doc(profile).set({'name': 'Babli', 'status': 'active', 'lockMode': ''});
  });

  test('a shopper is a customer', () async {
    expect(await serviceFor().checkSession(), SessionCheck.customer);
    expect(await serviceFor().isAdmin(), isFalse);
  });

  test("Users role 'admin' is an admin", () async {
    await db.doc(user).update({'role': 'admin'});
    expect(await serviceFor().checkSession(), SessionCheck.admin);
    expect(await serviceFor().isAdmin(), isTrue);
    expect(await serviceFor().isAdmin(forceRefresh: true), isTrue);
  });

  test('the admin claim alone is ignored', () async {
    var claimed = MockUser(uid: uid, email: 'u1@babli.test', customClaim: {'admin': true});
    expect(await serviceFor(mockUser: claimed).checkSession(), SessionCheck.customer);
  });

  test('a legacy root Users role does not count', () async {
    await db.doc('Users/$uid').set({'role': 'admin'});
    expect(await serviceFor().checkSession(), SessionCheck.customer);
  });

  test('an admin of a locked business is adminLocked (any lock mode)', () async {
    await db.doc(user).update({'role': 'admin'});
    for (var mode in ['admin', 'all']) {
      await db.doc(profile).update({'status': 'locked', 'lockMode': mode});
      expect(await serviceFor().checkSession(), SessionCheck.adminLocked, reason: mode);
      expect(await serviceFor().isAdmin(), isFalse, reason: mode);
    }
  });

  test("a shopper while the store is locked for everyone is storeUnavailable", () async {
    await db.doc(profile).update({'status': 'locked', 'lockMode': 'all'});
    expect(await serviceFor().checkSession(), SessionCheck.storeUnavailable);
  });

  test("a shopper while only admins are locked out is a customer", () async {
    await db.doc(profile).update({'status': 'locked', 'lockMode': 'admin'});
    expect(await serviceFor().checkSession(), SessionCheck.customer);
  });

  test('an active PlatformAdmins record is a Super Admin in the store app', () async {
    await db.doc('PlatformAdmins/$uid').set({'active': true, 'email': 'u1@babli.test'});
    await db.doc(user).update({'role': 'admin'});
    expect(await serviceFor().checkSession(), SessionCheck.superAdminInStoreApp);
    expect(await serviceFor().isAdmin(), isFalse);
  });

  test('an inactive PlatformAdmins record is ignored', () async {
    await db.doc('PlatformAdmins/$uid').set({'active': false});
    expect(await serviceFor().checkSession(), SessionCheck.customer);
  });

  test('missing profile documents: customer', () async {
    var empty = FakeFirebaseFirestore();
    var service = AuthFirebaseServiceImpl(
      firestore: empty,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
    );
    expect(await service.checkSession(), SessionCheck.customer);
  });

  test('disabled and expired sessions are still detected by the token refresh', () async {
    await db.doc(user).update({'role': 'admin'});
    expect(await serviceFor(mockUser: _RejectedUser('user-disabled')).checkSession(), SessionCheck.disabled);
    expect(await serviceFor(mockUser: _RejectedUser('user-token-expired')).checkSession(), SessionCheck.expired);
    // Server not reachable: the documents decide.
    expect(await serviceFor(mockUser: _RejectedUser('network-request-failed')).checkSession(), SessionCheck.admin);
  });

  test('signed out: expired', () async {
    var service = AuthFirebaseServiceImpl(firestore: db, auth: MockFirebaseAuth());
    expect(await service.checkSession(), SessionCheck.expired);
    expect(await service.isAdmin(), isFalse);
  });

  test('a session from another account pool than TENANT_ID is expired', () async {
    await db.doc(user).update({'role': 'admin'});
    const tenantBuild = FirestorePaths(BusinessContext(businessId: 'babli', tenantId: 'babli-x1y2z'));
    AuthFirebaseServiceImpl service(String ? tenant) => AuthFirebaseServiceImpl(
      firestore: db,
      paths: tenantBuild,
      auth: MockFirebaseAuth(signedIn: true, mockUser: _TenantUser(tenant)),
    );
    // A project-pool session left over after the move to a tenant.
    expect(await service(null).checkSession(), SessionCheck.expired);
    expect(await service(null).isAdmin(), isFalse);
    expect(await service('other-tenant').checkSession(), SessionCheck.expired);
    expect(await service('babli-x1y2z').checkSession(), SessionCheck.admin);

    // And a tenant session in the project-pool build.
    var projectPool = AuthFirebaseServiceImpl(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: _TenantUser('babli-x1y2z')),
    );
    expect(await projectPool.checkSession(), SessionCheck.expired);
  });

  group('signup', () {
    UserCreationReq request(String email) =>
      UserCreationReq(firstName: 'Asha', lastName: 'R', email: email, password: 'secret1')
        ..gender = 2
        ..age = '25-34';

    test('trims the email it creates the account and profile with', () async {
      var auth = MockFirebaseAuth();
      var result = await AuthFirebaseServiceImpl(firestore: db, auth: auth).signup(request('  asha@babli.test '));
      expect(result.isRight(), isTrue, reason: '$result');
      var profile = (await db.doc('Businesses/babli/Users/${auth.currentUser!.uid}').get()).data()!;
      expect(profile['email'], 'asha@babli.test');
    });

    test('every auth error has a message', () async {
      for (var code in ['invalid-email', 'network-request-failed', 'too-many-requests', 'operation-not-allowed', 'x']) {
        expect(AuthFirebaseServiceImpl.signupMessage(code), isNotEmpty, reason: code);
      }
      var auth = _FailingSignupAuth('network-request-failed');
      var result = await AuthFirebaseServiceImpl(firestore: db, auth: auth).signup(request('asha@babli.test'));
      expect(result.fold((l) => l, (r) => null), 'No internet connection. Please try again.');
    });

    test('a refused profile write removes the new account and explains', () async {
      var auth = MockFirebaseAuth();
      var refusing = FakeFirebaseFirestore(securityRules: _denyAll);
      var service = AuthFirebaseServiceImpl(firestore: refusing, auth: auth);
      var result = await service.signup(request('asha@babli.test'));
      expect(result.fold((l) => l, (r) => null), AuthFirebaseServiceImpl.profileFailed);
      expect(auth.currentUser, isNull);
    });
  });
}
