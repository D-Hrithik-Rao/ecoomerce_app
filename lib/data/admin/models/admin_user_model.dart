import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

/// Tolerant reader of `Users/{uid}` documents. Signup writes firstName,
/// lastName, email, gender (int), age (String), image and userId, but older
/// or partial profiles (missing names, a numeric age, a double gender) still
/// map to a user instead of failing the whole list.
class AdminUserModel {
  final String userId;
  final String firstName;
  final String lastName;
  final String email;
  final int ? gender;
  final String ? age;
  final String ? image;
  final AccountStatus accountStatus;
  final bool isAdmin;

  const AdminUserModel({
    required this.userId,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.gender,
    required this.age,
    required this.image,
    required this.accountStatus,
    required this.isAdmin,
  });

  /// [userId] is the document id (the Firebase Authentication uid).
  factory AdminUserModel.fromMap(String userId, Map<String, dynamic> map) {
    return AdminUserModel(
      userId: userId,
      firstName: _text(map['firstName']),
      lastName: _text(map['lastName']),
      email: _text(map['email']),
      gender: _gender(map['gender']),
      age: _optionalText(map['age']),
      image: _optionalText(map['image']),
      accountStatus: AccountStatus.fromValue(map['accountStatus']),
      // Display mirror of the admin claim, written only by trusted code.
      isAdmin: map['role'] == 'admin',
    );
  }

  /// True for the `{userId, accountStatus: 'deleted', deletedAt, deletedBy}`
  /// tombstone that deleteUserAccount leaves behind.
  static bool isTombstone(Map<String, dynamic> ? map) {
    return map != null && AccountStatus.fromValue(map['accountStatus']) == AccountStatus.deleted;
  }

  /// Orders users by name (case-insensitive), then email and uid.
  static int compareByName(AdminUserEntity a, AdminUserEntity b) {
    var byName = a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    if (byName != 0) return byName;
    var byEmail = a.email.toLowerCase().compareTo(b.email.toLowerCase());
    if (byEmail != 0) return byEmail;
    return a.userId.compareTo(b.userId);
  }

  static String _text(Object ? value) {
    if (value == null) return '';
    return value is String ? value : value.toString();
  }

  static String ? _optionalText(Object ? value) {
    var text = _text(value);
    return text.trim().isEmpty ? null : text;
  }

  /// 1 (Men) or 2 (Women); anything else counts as not set.
  static int ? _gender(Object ? value) {
    int ? parsed;
    if (value is num) {
      parsed = value.toInt();
    } else if (value is String) {
      parsed = int.tryParse(value.trim());
    }
    return parsed == 1 || parsed == 2 ? parsed : null;
  }
}

extension AdminUserXModel on AdminUserModel {
  AdminUserEntity toEntity() {
    return AdminUserEntity(
      userId: userId,
      firstName: firstName,
      lastName: lastName,
      email: email,
      gender: gender,
      age: age,
      image: image,
      accountStatus: accountStatus,
      isAdmin: isAdmin,
    );
  }
}
