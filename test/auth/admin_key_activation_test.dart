import 'dart:convert';

import 'package:babli_fashion/data/auth/models/admin_key_activation_req.dart';
import 'package:babli_fashion/data/auth/source/admin_key_firebase_service.dart';
import 'package:babli_fashion/domain/auth/entity/admin_key.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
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
      expect(result.getOrElse(() => ''), AdminKeyMessages.activated, reason: '$result');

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
      expect(result.swap().getOrElse(() => ''), AdminKeyMessages.wrongPassword);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    for (var entry in {
      'missing': (null, AdminKeyMessages.notFound),
      'used': ('used', AdminKeyMessages.used),
      'revoked': ('revoked', AdminKeyMessages.revoked),
    }.entries) {
      test('a ${entry.key} key is refused without writing the batch', () async {
        if (entry.value.$1 != null) await addKey(status: entry.value.$1!);
        var auth = MockFirebaseAuth();
        var result = await service(auth).activate(request());
        expect(result.swap().getOrElse(() => ''), entry.value.$2);
        var uid = auth.currentUser!.uid;
        expect((await db.doc('$business/Users/$uid').get()).data()!.containsKey('role'), isFalse);
        expect((await db.doc('$business/Admins/$uid').get()).exists, isFalse);
        expect((await db.collection('$business/AuditLog').get()).docs, isEmpty);
      });
    }

    test('an expired key is refused', () async {
      await addKey(expires: DateTime(2026, 11, 5));
      var result = await service(MockFirebaseAuth()).activate(request());
      expect(result.swap().getOrElse(() => ''), AdminKeyMessages.expired);
    });

    test('a key bound to another email is refused', () async {
      await addKey(boundEmail: 'owner@babli.test');
      var result = await service(MockFirebaseAuth()).activate(request());
      expect(result.swap().getOrElse(() => ''), AdminKeyMessages.otherEmail);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    test('an account that is already an admin keeps the key unused', () async {
      await addKey();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'role': 'admin'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      var result = await service(auth).activate(request());
      expect(result.getOrElse(() => ''), AdminKeyMessages.alreadyAdmin);
      expect((await db.doc('$business/AdminKeys/$keyId').get()).data()!['status'], 'unused');
    });

    test('a restricted account cannot become an admin', () async {
      await addKey();
      await db.doc('$business/Users/u1').set({'email': 'ravi@babli.test', 'userId': 'u1', 'accountStatus': 'restricted'});
      var auth = _ExistingAccountAuth(user: MockUser(uid: 'u1', email: 'ravi@babli.test'));
      var result = await service(auth).activate(request());
      expect(result.swap().getOrElse(() => ''), AdminKeyMessages.notActive);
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
