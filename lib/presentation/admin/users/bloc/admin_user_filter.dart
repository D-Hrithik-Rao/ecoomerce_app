import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

/// Role filter of the admin users list.
enum AdminUserRoleFilter {
  all,
  admins,
  customers;

  String get label {
    switch (this) {
      case AdminUserRoleFilter.all:
        return 'All';
      case AdminUserRoleFilter.admins:
        return 'Admins';
      case AdminUserRoleFilter.customers:
        return 'Customers';
    }
  }

  /// The role of [user] as a filter value: [admins] or [customers].
  static AdminUserRoleFilter of(AdminUserEntity user) =>
    user.isAdmin ? AdminUserRoleFilter.admins : AdminUserRoleFilter.customers;
}

/// Search, status and role filters of the admin users list. Pure Dart, so it
/// can be unit tested without Flutter.
class AdminUserFilter {
  /// Matched case-insensitively against the full name and the email, or
  /// exactly against the user ID.
  final String query;

  /// `null` shows every status.
  final AccountStatus ? status;
  final AdminUserRoleFilter role;

  const AdminUserFilter({
    this.query = '',
    this.status,
    this.role = AdminUserRoleFilter.all,
  });

  AdminUserFilter withQuery(String query) =>
    AdminUserFilter(query: query, status: status, role: role);

  AdminUserFilter withStatus(AccountStatus ? status) =>
    AdminUserFilter(query: query, status: status, role: role);

  AdminUserFilter withRole(AdminUserRoleFilter role) =>
    AdminUserFilter(query: query, status: status, role: role);

  /// The query trimmed, lower-cased and with single spaces.
  String get normalizedQuery => _normalize(query);

  bool get hasQuery => normalizedQuery.isNotEmpty;

  bool get hasStatus => status != null;

  bool get hasRole => role != AdminUserRoleFilter.all;

  bool get isActive => hasQuery || hasStatus || hasRole;

  bool matchesQuery(AdminUserEntity user) {
    var query = normalizedQuery;
    if (query.isEmpty) return true;
    var name = _normalize('${user.firstName} ${user.lastName}');
    return name.contains(query) ||
      user.email.toLowerCase().contains(query) ||
      user.userId.toLowerCase() == query;
  }

  bool matchesStatus(AdminUserEntity user) => status == null || user.accountStatus == status;

  bool matchesRole(AdminUserEntity user) =>
    role == AdminUserRoleFilter.all || AdminUserRoleFilter.of(user) == role;

  bool matches(AdminUserEntity user) =>
    matchesQuery(user) && matchesStatus(user) && matchesRole(user);

  List<AdminUserEntity> apply(List<AdminUserEntity> users) => users.where(matches).toList();

  static String _normalize(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
