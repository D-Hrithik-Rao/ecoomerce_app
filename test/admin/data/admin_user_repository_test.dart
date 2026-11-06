import 'package:babli_fashion/core/configs/app_flags.dart';
import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/repository/admin_user_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/admin_functions_gateway.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late FakeAdminFunctionsGateway functions;
  late AdminUserRepositoryImpl repository;

  CollectionReference<Map<String, dynamic>> users() => firestore.collection('Businesses/babli/Users');

  Future<Map<String, dynamic>> userData(String uid) async {
    return (await users().doc(uid).get()).data()!;
  }

  Map<String, dynamic> profile({String first = 'Zoe', String last = 'Adams', String email = 'zoe@example.com'}) {
    return {
      'firstName': first,
      'lastName': last,
      'email': email,
      'gender': 2,
      'age': '18 - 25',
      'image': null,
      'userId': 'u1',
    };
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = FakeAdminFunctionsGateway();
    // Blaze mode: Cloud Functions enabled (the Spark default is tested below).
    repository = AdminUserRepositoryImpl(
      firestore: firestore,
      auth: signedInAdmin(),
      functions: functions,
      flags: const AppFlags(functionsEnabled: true),
    );
  });

  group('getUsers', () {
    test('maps profiles tolerantly, skips deleted-account tombstones and sorts by name', () async {
      await users().doc('u1').set({...profile(first: 'zoe'), 'image': null});
      await users().doc('u2').set({
        'firstName': 'Amit',
        'lastName': 'Shah',
        'email': 'amit@example.com',
        'gender': 1.0,
        'age': 30,
        'accountStatus': 'restricted',
        'role': 'admin',
        'userId': 'u2',
      });
      await users().doc('u3').set({'email': 'b@example.com'});
      await users().doc('u4').set({
        'userId': 'u4',
        'accountStatus': 'deleted',
        'deletedAt': Timestamp.now(),
        'deletedBy': adminUid,
      });
      await users().doc('u5').set({
        'firstName': 'bob',
        'gender': 'x',
        'accountStatus': 'surprise',
        'image': 'https://example.com/bob.png',
      });

      var list = valueOf(await repository.getUsers());

      expect(list.map((user) => user.userId), ['u2', 'u3', 'u5', 'u1']);

      var amit = list[0];
      expect(amit.fullName, 'Amit Shah');
      expect(amit.gender, 1);
      expect(amit.age, '30');
      expect(amit.accountStatus, AccountStatus.restricted);
      expect(amit.isAdmin, isTrue);

      var partial = list[1];
      expect(partial.firstName, '');
      expect(partial.lastName, '');
      expect(partial.email, 'b@example.com');
      expect(partial.fullName, 'b@example.com');
      expect(partial.gender, isNull);
      expect(partial.age, isNull);
      expect(partial.image, isNull);
      expect(partial.accountStatus, AccountStatus.active);
      expect(partial.isAdmin, isFalse);

      var bob = list[2];
      expect(bob.gender, isNull);
      expect(bob.accountStatus, AccountStatus.active);
      expect(bob.image, 'https://example.com/bob.png');

      var zoe = list[3];
      expect(zoe.gender, 2);
      expect(zoe.genderLabel, 'Women');
      expect(zoe.age, '18 - 25');
      expect(zoe.image, isNull);
    });

    test('returns an empty list when there are no users', () async {
      expect(valueOf(await repository.getUsers()), isEmpty);
    });
  });

  group('getUser', () {
    test('returns the profile, a tombstone as deleted, and a message when missing', () async {
      await users().doc('u1').set(profile());
      await users().doc('gone').set({'userId': 'gone', 'accountStatus': 'deleted'});

      expect(valueOf(await repository.getUser('u1')).fullName, 'Zoe Adams');
      expect(valueOf(await repository.getUser('gone')).accountStatus, AccountStatus.deleted);
      expect(errorOf(await repository.getUser('missing')), 'This user no longer exists.');
      expect(errorOf(await repository.getUser('')), 'This user no longer exists.');
    });
  });

  group('updateProfile', () {
    const allowed = {'firstName', 'lastName', 'gender', 'age', 'updatedAt', 'updatedBy'};

    Set<String> changedKeys(Map<String, dynamic> before, Map<String, dynamic> after) {
      return {...before.keys, ...after.keys}.where((key) => before[key] != after[key]).toSet();
    }

    test('writes only the allowed fields plus updatedAt/updatedBy', () async {
      await users().doc('u1').set({...profile(), 'accountStatus': 'restricted', 'image': 'https://example.com/z.png'});
      var before = await userData('u1');

      var result = await repository.updateProfile(
        'u1',
        const UserProfileUpdate(firstName: '  Zoe ', lastName: ' Adams-Lee ', gender: 1),
      );

      var saved = valueOf(result);
      var after = await userData('u1');
      expect(changedKeys(before, after).difference(allowed), isEmpty);
      expect(after['firstName'], 'Zoe');
      expect(after['lastName'], 'Adams-Lee');
      expect(after['gender'], 1);
      // age was null in the update: left unchanged
      expect(after['age'], '18 - 25');
      expect(after['email'], 'zoe@example.com');
      expect(after['image'], 'https://example.com/z.png');
      expect(after['accountStatus'], 'restricted');
      expect(after.containsKey('role'), isFalse);
      expect(after['updatedBy'], adminUid);
      expect(after['updatedAt'], isA<Timestamp>());

      expect(saved.fullName, 'Zoe Adams-Lee');
      expect(saved.gender, 1);
      expect(saved.age, '18 - 25');
      expect(saved.accountStatus, AccountStatus.restricted);
    });

    test('updates the age and leaves a null gender untouched', () async {
      await users().doc('u1').set(profile());

      var saved = valueOf(await repository.updateProfile(
        'u1',
        const UserProfileUpdate(firstName: 'Zoe', lastName: 'Adams', age: '26 - 35'),
      ));

      var after = await userData('u1');
      expect(after['age'], '26 - 35');
      expect(after['gender'], 2);
      expect(saved.age, '26 - 35');
    });

    test('refuses invalid input, tombstones, missing profiles and signed-out sessions', () async {
      await users().doc('u1').set(profile());
      await users().doc('gone').set({'userId': 'gone', 'accountStatus': 'deleted'});
      var before = await userData('u1');

      expect(
        errorOf(await repository.updateProfile('u1', const UserProfileUpdate(firstName: 'Zoe', lastName: 'Adams', gender: 3))),
        'Choose Men or Women.',
      );
      expect(
        errorOf(await repository.updateProfile('u1', const UserProfileUpdate(firstName: ' ', lastName: 'Adams'))),
        'First and last name are required.',
      );
      expect(
        errorOf(await repository.updateProfile('gone', const UserProfileUpdate(firstName: 'A', lastName: 'B'))),
        'This account was deleted and can no longer be changed.',
      );
      expect(
        errorOf(await repository.updateProfile('nobody', const UserProfileUpdate(firstName: 'A', lastName: 'B'))),
        'This user no longer exists.',
      );

      var signedOutRepository = AdminUserRepositoryImpl(firestore: firestore, auth: signedOut(), functions: functions);
      expect(
        errorOf(await signedOutRepository.updateProfile('u1', const UserProfileUpdate(firstName: 'Eve', lastName: 'Adams'))),
        AdminErrorMessages.sessionExpired,
      );

      expect(await userData('u1'), before);
    });
  });

  group('setAccountStatus', () {
    test('uses the Cloud Function when it is deployed', () async {
      await users().doc('u1').set(profile());
      functions.results[AdminFunctionNames.setUserAccountStatus] = {
        'uid': 'u1',
        'status': 'disabled',
        'authDisabled': true,
      };

      var change = valueOf(await repository.setAccountStatus('u1', AccountStatus.disabled));

      expect(change.status, AccountStatus.disabled);
      expect(change.authAccountUpdated, isTrue);
      expect(functions.calls, hasLength(1));
      expect(functions.calls.single.name, 'setUserAccountStatus');
      expect(functions.calls.single.data, {'uid': 'u1', 'status': 'disabled'});
      // The function writes Firestore itself (Admin SDK); the client does not.
      expect((await userData('u1')).containsKey('accountStatus'), isFalse);
    });

    for (var notDeployed in [
      TestFunctionsException('not-found', 'NOT_FOUND'),
      TestFunctionsException('not-found'),
      TestFunctionsException('unimplemented', 'UNIMPLEMENTED'),
    ]) {
      test('falls back to Firestore when the functions are not deployed (${notDeployed.code})', () async {
        await users().doc('u1').set(profile());
        functions.error = notDeployed;

        var change = valueOf(await repository.setAccountStatus('u1', AccountStatus.restricted));

        expect(change.status, AccountStatus.restricted);
        expect(change.authAccountUpdated, isFalse);
        var data = await userData('u1');
        expect(data['accountStatus'], 'restricted');
        expect(data['updatedBy'], adminUid);
        expect(data['updatedAt'], isA<Timestamp>());
        expect(data.containsKey('accountStatusUpdatedAt'), isFalse);
        expect(data['firstName'], 'Zoe');
      });
    }

    for (var networkError in [
      TestFunctionsException('unavailable', 'UNAVAILABLE'),
      TestFunctionsException('internal', 'internal'),
    ]) {
      test('a network failure (${networkError.code}) is reported and never falls back to Firestore', () async {
        await users().doc('u1').set(profile());
        functions.error = networkError;

        var error = errorOf(await repository.setAccountStatus('u1', AccountStatus.disabled));

        expect(error, anyOf(AdminErrorMessages.unavailable, AdminErrorMessages.serverFailed));
        expect((await userData('u1')).containsKey('accountStatus'), isFalse);
      });
    }

    test('the fallback never changes an admin or a deleted account', () async {
      await users().doc('boss').set({...profile(), 'role': 'admin'});
      await users().doc('gone').set({'userId': 'gone', 'accountStatus': 'deleted'});
      functions.error = TestFunctionsException('not-found', 'NOT_FOUND');

      expect(
        errorOf(await repository.setAccountStatus('boss', AccountStatus.disabled)),
        contains('remove their admin access first'),
      );
      expect((await userData('boss')).containsKey('accountStatus'), isFalse);
      expect(
        errorOf(await repository.setAccountStatus('gone', AccountStatus.active)),
        'This account was deleted and can no longer be changed.',
      );
      expect((await userData('gone'))['accountStatus'], 'deleted');
    });

    test('shows the server message for other function errors and does not fall back', () async {
      await users().doc('u1').set(profile());

      functions.error = TestFunctionsException('permission-denied', 'Only admins can change account status.');
      expect(
        errorOf(await repository.setAccountStatus('u1', AccountStatus.disabled)),
        'Only admins can change account status.',
      );

      functions.error = TestFunctionsException('not-found', 'No user with that id.');
      expect(errorOf(await repository.setAccountStatus('u1', AccountStatus.disabled)), 'No user with that id.');

      functions.error = TestFunctionsException('failed-precondition', "You can't change another admin's status.");
      expect(
        errorOf(await repository.setAccountStatus('u1', AccountStatus.disabled)),
        "You can't change another admin's status.",
      );

      functions.error = TestFunctionsException('permission-denied');
      expect(errorOf(await repository.setAccountStatus('u1', AccountStatus.disabled)), AdminErrorMessages.permissionDenied);

      expect((await userData('u1')).containsKey('accountStatus'), isFalse);
    });

    test('refuses the own account and the deleted status without calling the function', () async {
      expect(
        errorOf(await repository.setAccountStatus(adminUid, AccountStatus.disabled)),
        "You can't change the status of your own account.",
      );
      expect(
        errorOf(await repository.setAccountStatus('u1', AccountStatus.deleted)),
        'Choose Active, Restricted or Deactivated.',
      );
      expect(functions.calls, isEmpty);
    });
  });

  group('deleteUser', () {
    test('calls deleteUserAccount and reports the kept orders', () async {
      functions.results[AdminFunctionNames.deleteUserAccount] = {
        'uid': 'u1',
        'authDeleted': true,
        'profileDeleted': true,
        'ordersRetained': 3,
      };
      expect(valueOf(await repository.deleteUser('u1')), 'Account deleted. 3 orders were kept as business records.');
      expect(functions.calls.single.name, 'deleteUserAccount');
      expect(functions.calls.single.data, {'uid': 'u1'});

      functions.results[AdminFunctionNames.deleteUserAccount] = {'ordersRetained': 1};
      expect(valueOf(await repository.deleteUser('u1')), 'Account deleted. 1 order was kept as a business record.');

      functions.results[AdminFunctionNames.deleteUserAccount] = {'ordersRetained': 0};
      expect(valueOf(await repository.deleteUser('u1')), 'Account deleted. The customer had no orders.');
    });

    test('maps errors and never deletes anything itself', () async {
      await users().doc('u1').set(profile());

      functions.error = TestFunctionsException('not-found', 'NOT_FOUND');
      expect(errorOf(await repository.deleteUser('u1')), AdminErrorMessages.functionsNotDeployed);

      functions.error = TestFunctionsException('permission-denied');
      expect(errorOf(await repository.deleteUser('u1')), AdminErrorMessages.permissionDenied);

      functions.error = TestFunctionsException('failed-precondition', 'Admins must be demoted before deletion.');
      expect(errorOf(await repository.deleteUser('u1')), 'Admins must be demoted before deletion.');

      expect(errorOf(await repository.deleteUser(adminUid)), "You can't delete your own account.");
      expect(await userData('u1'), profile());
    });
  });

  group('Spark plan (Cloud Functions disabled, the default)', () {
    late AdminUserRepositoryImpl spark;

    setUp(() {
      spark = AdminUserRepositoryImpl(firestore: firestore, auth: signedInAdmin(), functions: functions);
    });

    test('the account status is written straight to Firestore, no callable', () async {
      await users().doc('u1').set(profile());

      var change = valueOf(await spark.setAccountStatus('u1', AccountStatus.disabled));

      expect(change.status, AccountStatus.disabled);
      expect(change.authAccountUpdated, isFalse);
      expect(functions.calls, isEmpty);
      var data = await userData('u1');
      expect(data['accountStatus'], 'disabled');
      expect(data['updatedBy'], adminUid);
      expect(data['updatedAt'], isA<Timestamp>());
      // Only the keys the rules allow an admin to change.
      expect(data.keys.toSet(), {...profile().keys, 'accountStatus', 'updatedAt', 'updatedBy'});
    });

    test('an admin, the own account and deleted accounts are refused', () async {
      await users().doc('boss').set({...profile(), 'role': 'admin'});
      await users().doc('gone').set({'userId': 'gone', 'accountStatus': 'deleted'});

      expect(errorOf(await spark.setAccountStatus('boss', AccountStatus.restricted)), AdminUserRepositoryImpl.adminStatusLocked);
      expect(errorOf(await spark.setAccountStatus(adminUid, AccountStatus.restricted)), "You can't change the status of your own account.");
      expect(errorOf(await spark.setAccountStatus('gone', AccountStatus.active)), 'This account was deleted and can no longer be changed.');
      expect((await userData('boss')).containsKey('accountStatus'), isFalse);
      expect(functions.calls, isEmpty);
    });

    test('deleting an account is available only after the upgrade', () async {
      await users().doc('u1').set(profile());
      expect(errorOf(await spark.deleteUser('u1')), 'Available after upgrade.');
      expect(functions.calls, isEmpty);
      expect(await userData('u1'), profile());
    });
  });

  group('getAgeOptions', () {
    test('returns the stored values in order, skipping empty ones', () async {
      var ages = firestore.collection('Ages');
      await ages.doc('a1').set({'value': '18 - 25'});
      await ages.doc('a2').set({'value': ''});
      await ages.doc('a3').set({'value': '26 - 35'});
      await ages.doc('a4').set({'label': 'no value'});
      await ages.doc('a5').set({'value': '26 - 35'});
      await ages.doc('a6').set({'value': 36});

      expect(valueOf(await repository.getAgeOptions()), ['18 - 25', '26 - 35', '36']);
    });
  });
}
