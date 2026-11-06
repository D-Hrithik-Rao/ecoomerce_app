import 'package:babli_fashion/domain/auth/entity/account_status.dart';

/// A registered user as seen by admins (from the existing `Users` collection).
class AdminUserEntity {
  final String userId;
  final String firstName;
  final String lastName;
  final String email;

  /// 1 = Men, 2 = Women, as chosen at signup.
  final int ? gender;

  /// Age range chosen at signup (a value from the `Ages` collection).
  final String ? age;
  final String ? image;
  final AccountStatus accountStatus;

  /// Mirror of the `admin` custom claim (`role: 'admin'`), written only by
  /// trusted server code. Display only; never used for authorization.
  final bool isAdmin;

  const AdminUserEntity({
    required this.userId,
    required this.firstName,
    required this.lastName,
    required this.email,
    this.gender,
    this.age,
    this.image,
    this.accountStatus = AccountStatus.active,
    this.isAdmin = false,
  });

  String get fullName {
    var name = '$firstName $lastName'.trim();
    return name.isEmpty ? email : name;
  }

  String get genderLabel {
    switch (gender) {
      case 1:
        return 'Men';
      case 2:
        return 'Women';
      default:
        return 'Not set';
    }
  }

  AdminUserEntity copyWith({
    String ? firstName,
    String ? lastName,
    int ? gender,
    String ? age,
    AccountStatus ? accountStatus,
    bool ? isAdmin,
  }) {
    return AdminUserEntity(
      userId: userId,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      email: email,
      gender: gender ?? this.gender,
      age: age ?? this.age,
      image: image,
      accountStatus: accountStatus ?? this.accountStatus,
      isAdmin: isAdmin ?? this.isAdmin,
    );
  }
}

/// Result of changing a user's [AccountStatus].
class AccountStatusChange {
  final AccountStatus status;

  /// True when the Firebase Authentication account was also enabled or
  /// disabled (requires the admin Cloud Functions). When false, only the
  /// Firestore `accountStatus` was written: the app and security rules still
  /// enforce it, but the user can technically still sign in.
  final bool authAccountUpdated;

  const AccountStatusChange({
    required this.status,
    required this.authAccountUpdated,
  });
}

/// Profile fields an admin may edit. Email is not editable here because the
/// sign-in email lives in Firebase Authentication, not in Firestore.
class UserProfileUpdate {
  final String firstName;
  final String lastName;
  final int ? gender;
  final String ? age;

  const UserProfileUpdate({
    required this.firstName,
    required this.lastName,
    this.gender,
    this.age,
  });
}
