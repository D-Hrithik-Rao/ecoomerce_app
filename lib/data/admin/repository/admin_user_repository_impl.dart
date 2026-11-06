import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:babli_fashion/core/configs/app_flags.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

import '../helpers/admin_errors.dart';
import '../helpers/admin_ids.dart';
import '../models/admin_user_model.dart';
import '../source/admin_firebase.dart';
import '../source/admin_functions_gateway.dart';

/// Users of the business (`Businesses/{bid}/Users`). The account status is
/// written to Firestore through the rules; with Cloud Functions enabled
/// ([AppFlags.functionsEnabled]) it goes through the setUserAccountStatus
/// function first, and deleting an account is available. The admin role is
/// never changed here (admins come only from Super Admin keys).
class AdminUserRepositoryImpl extends AdminUserRepository {
  static const _userMissing = 'This user no longer exists.';
  static const _userDeleted = 'This account was deleted and can no longer be changed.';

  final AdminFirebase _firebase;
  final AppFlags _flags;

  AdminUserRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    AdminFunctionsGateway ? functions,
    FirestorePaths ? paths,
    AppFlags ? flags,
  }) : _firebase = AdminFirebase(firestore: firestore, auth: auth, functions: functions, paths: paths),
       _flags = flags ?? const AppFlags.fromEnvironment();

  @override
  Future<Either<String, List<AdminUserEntity>>> getUsers() {
    return guardAdmin(() async {
      var snapshot = await _firebase.users.get();
      var users = <AdminUserEntity>[
        for (var doc in snapshot.docs)
          // Deleted accounts leave a tombstone without personal data.
          if (!AdminUserModel.isTombstone(doc.data()))
            AdminUserModel.fromMap(doc.id, doc.data()).toEntity(),
      ];
      users.sort(AdminUserModel.compareByName);
      return users;
    });
  }

  @override
  Future<Either<String, AdminUserEntity>> getUser(String userId) async {
    if (!AdminIds.isValid(userId)) return const Left(_userMissing);
    return guardAdmin(() async {
      var doc = await _firebase.users.doc(userId).get();
      var data = doc.data();
      if (!doc.exists || data == null) throw const AdminDataException(_userMissing);
      // A tombstone maps to AccountStatus.deleted.
      return AdminUserModel.fromMap(doc.id, data).toEntity();
    });
  }

  @override
  Future<Either<String, AdminUserEntity>> updateProfile(String userId, UserProfileUpdate update) async {
    if (!AdminIds.isValid(userId)) return const Left(_userMissing);
    var firstName = update.firstName.trim();
    var lastName = update.lastName.trim();
    if (firstName.isEmpty || lastName.isEmpty) {
      return const Left('First and last name are required.');
    }
    var gender = update.gender;
    if (gender != null && gender != 1 && gender != 2) {
      return const Left('Choose Men or Women.');
    }
    var age = update.age;
    if (age != null && age.length > 64) {
      return const Left('Choose a valid age range.');
    }

    return guardAdmin(() async {
      var ref = _firebase.users.doc(userId);
      await _editableProfile(ref);
      // Only these keys: email and image live in Firebase Authentication /
      // the customer app, role and accountStatus have their own flows. A
      // null gender or age leaves the stored value unchanged (the rules
      // require an int 1|2 and a String).
      await ref.update({
        'firstName': firstName,
        'lastName': lastName,
        if (gender != null) 'gender': gender,
        if (age != null) 'age': age,
        ..._firebase.adminStamp(),
      });
      var saved = await ref.get();
      return AdminUserModel.fromMap(saved.id, saved.data() ?? const {}).toEntity();
    });
  }

  @override
  Future<Either<String, AccountStatusChange>> setAccountStatus(String userId, AccountStatus status) async {
    if (!AdminIds.isValid(userId)) return const Left(_userMissing);
    if (!AccountStatus.assignable.contains(status)) {
      return const Left('Choose Active, Restricted or Deactivated.');
    }

    return guardAdmin(() async {
      if (userId == _firebase.currentUserId) {
        throw const AdminDataException("You can't change the status of your own account.");
      }
      if (_flags.functionsEnabled) {
        try {
          // Also disables (or re-enables) the Firebase Authentication account
          // and revokes its sessions.
          await _firebase.functions.call(AdminFunctionNames.setUserAccountStatus, {
            'uid': userId,
            'status': status.value,
          });
          return AccountStatusChange(status: status, authAccountUpdated: true);
        } catch (error) {
          if (!AdminErrorMapper.isFunctionUnavailable(error)) rethrow;
        }
      }

      // Spark plan (no Cloud Functions): write the Firestore status, which
      // the rules validate and enforce; the sign-in account stays enabled.
      var ref = _firebase.users.doc(userId);
      var data = await _editableProfile(ref);
      if (data['role'] == 'admin') {
        throw const AdminDataException(adminStatusLocked);
      }
      await ref.update({
        'accountStatus': status.value,
        ..._firebase.adminStamp(),
      });
      return AccountStatusChange(status: status, authAccountUpdated: false);
    }, timeout: adminCallableTimeout);
  }

  /// Why an admin's account status can't be changed here.
  static const adminStatusLocked =
    "An admin's account status can't be changed. Ask the Super Admin to remove their admin access first.";

  /// Shown for features that need Cloud Functions (Blaze plan).
  static const availableAfterUpgrade = 'Available after upgrade.';

  @override
  Future<Either<String, String>> deleteUser(String userId) async {
    if (!AdminIds.isValid(userId)) return const Left(_userMissing);
    if (!_flags.functionsEnabled) return const Left(availableAfterUpgrade);
    return guardAdmin(() async {
      if (userId == _firebase.currentUserId) {
        throw const AdminDataException("You can't delete your own account.");
      }
      var result = await _firebase.functions.call(AdminFunctionNames.deleteUserAccount, {
        'uid': userId,
      });
      return deletedMessage(result);
    }, timeout: adminCallableTimeout);
  }

  @override
  Future<Either<String, List<String>>> getAgeOptions() {
    return guardAdmin(() async {
      // Stored order (document id), as on the signup screen.
      var snapshot = await _firebase.ages.get();
      var values = <String>[];
      for (var doc in snapshot.docs) {
        var value = doc.data()['value'];
        var text = value == null ? '' : value.toString();
        if (text.trim().isEmpty || values.contains(text)) continue;
        values.add(text);
      }
      return values;
    });
  }

  /// Success message for a deleteUserAccount result.
  static String deletedMessage(Map<String, dynamic> result) {
    var retained = result['ordersRetained'];
    var orders = retained is num ? retained.toInt() : 0;
    if (orders <= 0) return 'Account deleted. The customer had no orders.';
    if (orders == 1) return 'Account deleted. 1 order was kept as a business record.';
    return 'Account deleted. $orders orders were kept as business records.';
  }

  /// Data of a profile that admins may still edit (exists, not deleted).
  Future<Map<String, dynamic>> _editableProfile(DocumentReference<Map<String, dynamic>> ref) async {
    var doc = await ref.get();
    var data = doc.data();
    if (!doc.exists || data == null) throw const AdminDataException(_userMissing);
    if (AdminUserModel.isTombstone(data)) throw const AdminDataException(_userDeleted);
    return data;
  }
}
