import 'dart:convert';
import 'dart:io';

import 'package:babli_fashion/data/auth/models/admin_key_activation_req.dart';
import 'package:babli_fashion/data/auth/source/admin_key_firebase_service.dart';
import 'package:babli_fashion/domain/auth/entity/admin_key.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:dartz/dartz.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// An account that already exists in this business: creating it again
/// fails with email-already-in-use, signing in works (or fails with
/// [signInError]).
class _ExistingAccountAuth extends MockFirebaseAuth {
  final String ? signInError;

  _ExistingAccountAuth({required MockUser user, this.signInError}) : super(mockUser: user);

  @override
  Future<UserCredential> createUserWithEmailAndPassword({required String email, required String password}) async {
    throw FirebaseAuthException(code: 'email-already-in-use');
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({required String email, required String password}) {
    if (signInError != null) throw FirebaseAuthException(code: signInError!);
    return super.signInWithEmailAndPassword(email: email, password: password);
  }
}

/// A sign-up that creates [user] (MockFirebaseAuth makes its own user, so
/// the delete of a refused new account could not be observed).
class _CreatingAuth extends MockFirebaseAuth {
  final MockUser user;

  _CreatingAuth(this.user) : super(mockUser: user);

  @override
  Future<UserCredential> createUserWithEmailAndPassword({required String email, required String password}) {
    return super.signInWithEmailAndPassword(email: email, password: password);
  }
}

/// An account whose email gets verified when [verified] is set (as if the
/// link was opened); counts the verification emails and token refreshes.
// ignore: must_be_immutable
class _VerifyingUser extends MockUser {
  bool verified = false;
  int emailsSent = 0;
  int forcedRefreshes = 0;
  bool deleted = false;

  _VerifyingUser() : super(uid: 'u1', email: 'ravi@babli.test', isEmailVerified: false);

  @override
  bool get emailVerified => verified;

  @override
  Future<void> sendEmailVerification([ActionCodeSettings ? actionCodeSettings]) async => emailsSent++;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async {
    if (forceRefresh) forcedRefreshes++;
    return 'token';
  }

  @override
  Future<void> delete() async => deleted = true;
}

String ? errorOf(Either<String, AdminKeyActivation> result) => result.fold((error) => error, (_) => null);

void main() {
  const key = 'bbl7-k9q2 mxd4-tpra';
  const normalised = 'BBL7K9Q2MXD4TPRA';
  final keyId = sha256.convert(utf8.encode(normalised)).toString();
  final now = DateTime(2026, 11, 6, 12);
  const business = 'Businesses/babli';

  group('AdminKey', () {
    test('normalises to upper case without dashes or spaces', () {
      expect(AdminKey.normalise(key), normalised);
      expect(AdminKey.normalise(' BBL7-K9Q2-MXD4-TPRA '), normalised);
    });

    test('the document id is the lower-case sha256 hex of the normalised key', () {
      expect(AdminKey.hashOf(key), keyId);
      expect(AdminKey.hashOf('BBL7-K9Q2-MXD4-TPRA'), keyId);
      expect(keyId, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(AdminKey.last4(key), 'TPRA');
    });

    test('checks the 16-character format', () {
      expect(AdminKey.formatError(key), isNull);
      expect(AdminKey.formatError(''), 'Enter the admin key.');
      expect(AdminKey.formatError('BBL7-K9Q2'), isNotNull);
      // 0, O, 1 and I are never used in keys.
      expect(AdminKey.formatError('BBL7-K9Q2-MXD4-TPR0'), isNotNull);
    });
  });

  group('keyProblem', () {
    Map<String, dynamic> keyDoc({String status = 'unused', String boundEmail = '', DateTime ? expires}) => {
      'status': status,
      'boundEmail': boundEmail,
      'expiresAt': Timestamp.fromDate(expires ?? DateTime(2026, 12, 1)),
    };

    test('explains every refusal', () {
      String ? problem(Map<String, dynamic> ? doc, [String email = 'ravi@babli.test']) =>
        AdminKeyFirebaseServiceImpl.keyProblem(doc, email: email, now: now);
      expect(problem(null), AdminKeyMessages.notFound);
      expect(problem(keyDoc(status: 'used')), AdminKeyMessages.used);
      expect(problem(keyDoc(status: 'revoked')), AdminKeyMessages.revoked);
      expect(problem(keyDoc(expires: DateTime(2026, 11, 1))), AdminKeyMessages.expired);
      expect(problem(keyDoc(boundEmail: 'other@babli.test')), AdminKeyMessages.otherEmail);
      expect(problem(keyDoc(boundEmail: 'ravi@babli.test'), 'Ravi@Babli.Test'), isNull);
      expect(problem(keyDoc()), isNull);
    });
  });

  group('activate', () {
    late FakeFirebaseFirestore db;

    Future<void> addKey({String status = 'unused', String boundEmail = '', DateTime ? expires}) {
      return db.doc('$business/AdminKeys/$keyId').set({
        'keyHash': keyId,
        'last4': 'TPRA',
        'label': 'Owner',
        'boundEmail': boundEmail,
        'status': status,
        'expiresAt': Timestamp.fromDate(expires ?? DateTime(2026, 12, 1)),
        'createdAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
        'createdBy': 'sa1',
      });
    }

    AdminKeyFirebaseServiceImpl service(FirebaseAuth auth) =>
      AdminKeyFirebaseServiceImpl(firestore: db, auth: auth, now: () => now);

    AdminKeyActivationReq request({String email = 'ravi@babli.test', String password = 'secret1', String k = key}) =>
      AdminKeyActivationReq(key: k, name: 'Ravi Kumar', email: email, password: password);

    setUp(() async {
      db = FakeFirebaseFirestore();
    });

    test('a new account gets the signup profile, then the ONE activation batch', () async {
      await addKey();
      var auth = MockFirebaseAuth();
      var result = await service(auth).activate(request());
      expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.activated), reason: '$result');

      var uid = auth.currentUser!.uid;
      var profile = (await db.doc('$business/Users/$uid').get()).data()!;
      // Exactly the signup keys, plus the role the batch set.
      expect(profile.keys.toSet(), {'firstName', 'lastName', 'email', 'gender', 'age', 'image', 'userId', 'role'});
      expect(profile['firstName'], 'Ravi');
      expect(profile['lastName'], 'Kumar');
      expect(profile['email'], 'ravi@babli.test');
      expect(profile['gender'], 1);
      expect(profile['image'], isNull);
      expect(profile['userId'], uid);
      expect(profile['role'], 'admin');

      var keyDoc = (await db.doc('$business/AdminKeys/$keyId').get()).data()!;
      expect(keyDoc['status'], 'used');
      expect(keyDoc['usedBy'], uid);
      expect(keyDoc['usedAt'], isA<Timestamp>());
      expect(keyDoc['proof'], normalised);

      var admin = (await db.doc('$business/Admins/$uid').get()).data()!;
      expect(admin.keys.toSet(), {'uid', 'email', 'name', 'keyId', 'activatedAt', 'status'});
      expect(admin['uid'], uid);
      expect(admin['email'], 'ravi@babli.test');
      expect(admin['name'], 'Ravi Kumar');
      expect(admin['keyId'], keyId);
      expect(admin['activatedAt'], isA<Timestamp>());
      expect(admin['status'], 'active');

      var audit = await db.collection('$business/AuditLog').get();
      expect(audit.docs, hasLength(1));
      var entry = audit.docs.single.data();
      expect(entry.keys.toSet(), {'action', 'actorUid', 'actorRole', 'businessId', 'target', 'details', 'createdAt'});
      expect(entry['action'], 'admin.activate');
      expect(entry['actorUid'], uid);
      expect(entry['actorRole'], 'admin');
      expect(entry['businessId'], 'babli');
      expect(entry['target'], {'type': 'admin', 'id': uid});
      expect((entry['details'] as Map)['keyLast4'], 'TPRA');
      expect(entry['createdAt'], isA<Timestamp>());
    });

    test('the batch matches the shared fixture the rules suite can use', () async {
      await addKey();
      var auth = MockFirebaseAuth();
      expect((await service(auth).activate(request())).isRight(), isTrue);
      var uid = auth.currentUser!.uid;
      var fixture = jsonDecode(File('test/fixtures/rules/admin_key_activation_batch.json').readAsStringSync()) as Map;
      expect(fixture['proof'], normalised);

      String fill(String text) => text
        .replaceAll('<bid>', 'babli').replaceAll('<uid>', uid).replaceAll('<keyId>', keyId)
        .replaceAll('<email>', 'ravi@babli.test');
      Object ? expected(Object ? value) => switch (value) {
        Map map => {for (var e in map.entries) e.key: expected(e.value)},
        '<serverTimestamp>' => isA<Timestamp>(),
        String text => fill(text),
        _ => value,
      };
      for (var write in (fixture['writes'] as List).cast<Map>()) {
        var path = fill(write['path'] as String);
        var data = write['data'] as Map;
        Map<String, dynamic> stored;
        if (path.endsWith('<auto>')) {
          stored = (await db.collection(path.substring(0, path.lastIndexOf('/'))).get()).docs.single.data();
        } else {
          stored = (await db.doc(path).get()).data()!;
        }
        if (write['op'] == 'update') {
          stored = {for (var k in data.keys) k as String: stored[k]};
        }
        expect(stored, expected(data), reason: path);
      }
    });

    test('an existing account of this business signs in and keeps its profile', () async {
      await addKey(boundEmail: 'ravi@babli.test');
      await db.doc('$business/Users/u1').set({
        'firstName': 'Ravi', 'lastName': 'K', 'email': 'ravi@babli.test', 'gender': 1, 'age': '25-34',
        'image': null, 'userId': 'u1',
      });
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));

      var result = await service(auth).activate(request(email: 'RAVI@babli.test'));
      expect(result.isRight(), isTrue, reason: '$result');

      var profile = (await db.doc('$business/Users/u1').get()).data()!;
      expect(profile['age'], '25-34');
      expect(profile['role'], 'admin');
      expect((await db.doc('$business/Admins/u1').get()).data()!['keyId'], keyId);
    });

    test('a wrong password for an existing account is explained', () async {
      await addKey();
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'), signInError: 'invalid-credential');
      var result = await service(auth).activate(request());
      expect(errorOf(result), AdminKeyMessages.wrongPassword);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    for (var entry in {
      'missing': (null, AdminKeyMessages.notFound),
      'used': ('used', AdminKeyMessages.used),
      'revoked': ('revoked', AdminKeyMessages.revoked),
    }.entries) {
      test('a ${entry.key} key is refused without writing anything, and signs out', () async {
        if (entry.value.$1 != null) await addKey(status: entry.value.$1!);
        var auth = MockFirebaseAuth();
        var result = await service(auth).activate(request());
        expect(errorOf(result), entry.value.$2);
        // No stray session (the next start would open the shop) and no
        // shopper profile for the new account.
        expect(auth.currentUser, isNull);
        expect((await db.collection('$business/Users').get()).docs, isEmpty);
        expect((await db.collection('$business/Admins').get()).docs, isEmpty);
        expect((await db.collection('$business/AuditLog').get()).docs, isEmpty);
      });
    }

    test('a refused key deletes the account this attempt created, and keeps an existing one', () async {
      var created = _VerifyingUser();
      var newAccount = _CreatingAuth(created);
      expect(errorOf(await service(newAccount).activate(request())), AdminKeyMessages.notFound);
      expect(created.deleted, isTrue);
      expect(newAccount.currentUser, isNull);

      var existing = _VerifyingUser();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'firstName': 'Ravi'});
      var auth = _ExistingAccountAuth(user: existing);
      expect(errorOf(await service(auth).activate(request())), AdminKeyMessages.notFound);
      expect(existing.deleted, isFalse);
      expect(auth.currentUser, isNull);
      expect((await db.doc('$business/Users/u1').get()).data()!['firstName'], 'Ravi');
    });

    test('a deactivated shopper is refused and signed out', () async {
      await addKey();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'accountStatus': 'disabled'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      expect(errorOf(await service(auth).activate(request())), AdminKeyMessages.deactivated);
      expect(auth.currentUser, isNull);
    });

    test('a project-pool platform administrator is refused before any profile is written', () async {
      await addKey();
      await db.doc('PlatformAdmins/u1').set({'active': true, 'email': 'ravi@babli.test'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      expect(errorOf(await service(auth).activate(request())), AdminKeyMessages.platformAdmin);
      expect((await db.doc('$business/Users/u1').get()).exists, isFalse);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
      expect(auth.currentUser, isNull);
    });

    test('a locked store is reported before any profile is written', () async {
      await addKey();
      await db.doc('$business/Public/profile').set({'name': 'Babli', 'status': 'locked', 'lockMode': 'admin'});
      var auth = MockFirebaseAuth();
      expect(errorOf(await service(auth).activate(request())), AdminKeyMessages.storeLocked);
      expect((await db.collection('$business/Users').get()).docs, isEmpty);
      expect(auth.currentUser, isNull);
    });

    group('a key bound to an email', () {
      test('first sends a verification email and keeps the key unused', () async {
        await addKey(boundEmail: 'ravi@babli.test');
        var user = _VerifyingUser();
        var auth = _ExistingAccountAuth(user: user);
        var keys = service(auth);

        var result = await keys.activate(request());
        expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.verificationSent));
        expect(user.emailsSent, 1);
        expect(auth.currentUser, isNotNull, reason: 'signed in while the user opens the link');
        expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
        expect((await db.collection('$business/Users').get()).docs, isEmpty);

        // Continue before opening the link: still waiting, nothing sent again.
        result = await keys.continueAfterVerification(request());
        expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.stillUnverified));
        expect(user.emailsSent, 1);
        expect(auth.currentUser, isNotNull);

        // Link opened: reload + forced token refresh, then the batch.
        user.verified = true;
        result = await keys.continueAfterVerification(request());
        expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.activated), reason: '$result');
        expect(user.forcedRefreshes, greaterThanOrEqualTo(1));
        expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'used');
        expect((await db.doc('$business/Users/u1').get()).data()!['role'], 'admin');
      });

      test('can resend the email, and cancelling signs out', () async {
        await addKey(boundEmail: 'ravi@babli.test');
        var user = _VerifyingUser();
        var auth = _ExistingAccountAuth(user: user);
        var keys = service(auth);
        await keys.activate(request());
        expect(await keys.resendVerificationEmail(), const Right<String, String>(AdminKeyMessages.verificationResent));
        expect(user.emailsSent, 2);
        await keys.cancel();
        expect(auth.currentUser, isNull);
      });

      test('a verified account activates at once', () async {
        await addKey(boundEmail: 'ravi@babli.test');
        var user = _VerifyingUser()..verified = true;
        var auth = _ExistingAccountAuth(user: user);
        var result = await service(auth).activate(request());
        expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.activated), reason: '$result');
        expect(user.emailsSent, 0);
        expect(user.forcedRefreshes, 1);
      });
    });

    test('an expired key is refused', () async {
      await addKey(expires: DateTime(2026, 11, 5));
      var result = await service(MockFirebaseAuth()).activate(request());
      expect(errorOf(result), AdminKeyMessages.expired);
    });

    test('a key bound to another email is refused', () async {
      await addKey(boundEmail: 'owner@babli.test');
      var result = await service(MockFirebaseAuth()).activate(request());
      expect(errorOf(result), AdminKeyMessages.otherEmail);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    test('an account that is already an admin keeps the key unused', () async {
      await addKey();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'role': 'admin'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      var result = await service(auth).activate(request());
      expect(result, const Right<String, AdminKeyActivation>(AdminKeyActivation.alreadyAdmin));
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    test('a restricted account cannot become an admin', () async {
      await addKey();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'accountStatus': 'restricted'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      var result = await service(auth).activate(request());
      expect(errorOf(result), AdminKeyMessages.notActive);
    });

    test('form problems are reported before any account is created', () async {
      var auth = MockFirebaseAuth();
      expect((await service(auth).activate(request(k: 'ABC'))).isLeft(), isTrue);
      expect((await service(auth).activate(request(email: 'not-an-email'))).isLeft(), isTrue);
      expect((await service(auth).activate(request(password: '123'))).isLeft(), isTrue);
      expect(auth.currentUser, isNull);
    });
  });
}
