import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

import 'admin_user_filter.dart';

abstract class AdminUsersState {
  /// Kept in every state so a filter chosen while loading is not lost.
  final AdminUserFilter filter;
  const AdminUsersState({required this.filter});
}

class AdminUsersLoading extends AdminUsersState {
  const AdminUsersLoading({required super.filter});
}

class AdminUsersLoaded extends AdminUsersState {
  /// Every user (deleted accounts are not listed), sorted by name.
  final List<AdminUserEntity> users;

  /// The [users] that match [filter].
  final List<AdminUserEntity> visibleUsers;

  /// Uid of the signed-in admin, marked "You" in the list; null if unknown.
  final String ? currentUserId;

  /// Users matching the search and role filters, per status.
  final Map<AccountStatus, int> statusCounts;

  /// Users matching the search and role filters, whatever their status.
  final int statusMatches;

  /// Users matching the search and status filters, per role.
  final Map<AdminUserRoleFilter, int> roleCounts;

  /// Users matching the search and status filters, whatever their role.
  final int roleMatches;

  const AdminUsersLoaded({
    required super.filter,
    required this.users,
    required this.visibleUsers,
    required this.statusCounts,
    required this.statusMatches,
    required this.roleCounts,
    required this.roleMatches,
    this.currentUserId,
  });

  factory AdminUsersLoaded.from(
    List<AdminUserEntity> users,
    AdminUserFilter filter, {
    String ? currentUserId,
  }) {
    var statusCounts = <AccountStatus, int>{};
    var roleCounts = <AdminUserRoleFilter, int>{};
    var statusMatches = 0;
    var roleMatches = 0;
    var visible = <AdminUserEntity>[];
    for (var user in users) {
      if (!filter.matchesQuery(user)) continue;
      var roleMatch = filter.matchesRole(user);
      var statusMatch = filter.matchesStatus(user);
      if (roleMatch) {
        statusMatches++;
        statusCounts[user.accountStatus] = (statusCounts[user.accountStatus] ?? 0) + 1;
      }
      if (statusMatch) {
        roleMatches++;
        var role = AdminUserRoleFilter.of(user);
        roleCounts[role] = (roleCounts[role] ?? 0) + 1;
      }
      if (roleMatch && statusMatch) visible.add(user);
    }
    return AdminUsersLoaded(
      filter: filter,
      users: users,
      visibleUsers: visible,
      statusCounts: statusCounts,
      statusMatches: statusMatches,
      roleCounts: roleCounts,
      roleMatches: roleMatches,
      currentUserId: currentUserId,
    );
  }

  /// Number shown on a status chip; `null` is the "All" chip.
  int countForStatus(AccountStatus ? status) =>
    status == null ? statusMatches : (statusCounts[status] ?? 0);

  /// Number shown on a role chip.
  int countForRole(AdminUserRoleFilter role) =>
    role == AdminUserRoleFilter.all ? roleMatches : (roleCounts[role] ?? 0);

  bool isCurrentUser(AdminUserEntity user) =>
    currentUserId != null && user.userId == currentUserId;
}

class AdminUsersFailure extends AdminUsersState {
  final String errorMessage;
  const AdminUsersFailure({required super.filter, required this.errorMessage});
}
