import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';

/// A change being saved on the user detail screen. Only one runs at a time.
enum AdminUserTask {
  status,
  role,
  delete
}

class AdminUserDetailState {
  final AdminUserEntity user;

  /// Uid of the signed-in admin once [identityLoaded] (null if signed out).
  final String ? currentUserId;

  /// False until the signed-in admin's uid is known. Changes that are not
  /// allowed on your own account stay disabled until then.
  final bool identityLoaded;

  /// Change being saved; `null` while nothing is saving.
  final AdminUserTask ? task;

  /// Status being saved while [task] is [AdminUserTask.status].
  final AccountStatus ? pendingStatus;

  /// Result of the last status change made on this screen.
  final AccountStatusChange ? statusChange;

  /// True once something was saved (or a reload found changes), so the
  /// screen tells the users list to reload when it closes.
  final bool changed;

  const AdminUserDetailState({
    required this.user,
    this.currentUserId,
    this.identityLoaded = false,
    this.task,
    this.pendingStatus,
    this.statusChange,
    this.changed = false,
  });

  bool get isBusy => task != null;

  /// True when this is the signed-in admin's own account.
  bool get isSelf => identityLoaded && currentUserId != null && currentUserId == user.userId;

  bool get isDeleted => user.accountStatus == AccountStatus.deleted;

  /// True while the current status was saved by this screen without the
  /// admin Cloud Functions: only the Firestore `accountStatus` was written,
  /// the Firebase Authentication account was not enabled or disabled.
  bool get statusSavedInStoreOnly {
    var change = statusChange;
    return change != null && !change.authAccountUpdated && change.status == user.accountStatus;
  }

  /// Copy that keeps the running task and the last status change.
  AdminUserDetailState copyWith({
    AdminUserEntity ? user,
    String ? currentUserId,
    bool ? identityLoaded,
    bool ? changed,
  }) {
    return AdminUserDetailState(
      user: user ?? this.user,
      currentUserId: currentUserId ?? this.currentUserId,
      identityLoaded: identityLoaded ?? this.identityLoaded,
      task: task,
      pendingStatus: pendingStatus,
      statusChange: statusChange,
      changed: changed ?? this.changed,
    );
  }

  /// Starts saving [task]; [pendingStatus] is the status being saved.
  AdminUserDetailState startTask(AdminUserTask task, {AccountStatus ? pendingStatus}) {
    return AdminUserDetailState(
      user: user,
      currentUserId: currentUserId,
      identityLoaded: identityLoaded,
      task: task,
      pendingStatus: pendingStatus,
      statusChange: statusChange,
      changed: changed,
    );
  }

  /// Ends the running task, with the saved [user] and [statusChange] when
  /// the change succeeded.
  AdminUserDetailState finishTask({
    AdminUserEntity ? user,
    AccountStatusChange ? statusChange,
    bool ? changed,
  }) {
    return AdminUserDetailState(
      user: user ?? this.user,
      currentUserId: currentUserId,
      identityLoaded: identityLoaded,
      statusChange: statusChange ?? this.statusChange,
      changed: changed ?? this.changed,
    );
  }
}
