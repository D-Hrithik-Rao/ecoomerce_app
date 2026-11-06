import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/usecases/get_current_user_id.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_user_detail_state.dart';

/// Profile, account status, admin access and deletion of one user. Every
/// change goes through the admin use cases; the Firestore rules and the
/// Cloud Functions enforce the same limits as the checks here.
class AdminUserDetailCubit extends Cubit<AdminUserDetailState> {
  AdminUserDetailCubit(AdminUserEntity user) : super(AdminUserDetailState(user: user));

  static const _reloadError = 'Could not reload this user. Check your connection and try again.';
  static const _saveError = 'Could not save the change. Check your connection and try again.';
  static const _busy = 'Wait until the current change finishes.';
  static const _checkingIdentity = 'Still checking your account. Try again in a moment.';
  static const _deleted = 'This account was deleted and can no longer be changed.';

  /// Increments when a change starts or a newer profile arrives, so a reload
  /// that was already running cannot overwrite it.
  int _mutation = 0;

  /// Only the latest reload may update the state.
  int _reload = 0;

  /// Reads the signed-in admin's uid (once) and reloads the profile.
  /// Returns a user-facing error, or null on success.
  Future<String ?> reload() async {
    var request = ++_reload;
    if (!state.identityLoaded) {
      String ? uid;
      try {
        uid = await sl<GetCurrentUserIdUseCase>().call();
      } catch (_) {
        uid = null;
      }
      if (isClosed) return null;
      if (!state.identityLoaded) {
        emit(state.copyWith(currentUserId: uid, identityLoaded: true));
      }
    }

    var mutation = _mutation;
    Either<String, AdminUserEntity> result;
    try {
      result = await sl<GetAdminUserUseCase>().call(params: state.user.userId);
    } catch (_) {
      result = const Left(_reloadError);
    }
    if (isClosed || request != _reload || mutation != _mutation || state.isBusy) return null;

    return result.fold<String ?>(
      (error) => error,
      (fresh) {
        emit(state.copyWith(user: fresh, changed: state.changed || _differs(fresh, state.user)));
        return null;
      },
    );
  }

  /// Why [status] cannot be set now, or null when it can.
  String ? statusBlockedReason(AccountStatus status) {
    var current = state;
    if (current.isBusy) return _busy;
    if (!current.identityLoaded) return _checkingIdentity;
    if (current.isDeleted) return _deleted;
    if (current.isSelf) return "You can't change the status of your own account.";
    if (current.user.isAdmin) {
      return "An admin's account status can't be changed. Revoke their admin access first.";
    }
    if (!AccountStatus.assignable.contains(status)) return 'Choose Active, Restricted or Deactivated.';
    if (current.user.accountStatus == status) {
      return 'This account is already ${status.label.toLowerCase()}.';
    }
    return null;
  }

  Future<Either<String, AccountStatusChange>> setAccountStatus(AccountStatus status) async {
    var blocked = statusBlockedReason(status);
    if (blocked != null) return Left(blocked);

    var userId = state.user.userId;
    _mutation++;
    emit(state.startTask(AdminUserTask.status, pendingStatus: status));

    Either<String, AccountStatusChange> result;
    try {
      result = await sl<SetAccountStatusUseCase>().call(
        params: SetAccountStatusParams(userId: userId, status: status),
      );
    } catch (_) {
      result = const Left(_saveError);
    }
    if (isClosed) return result;

    return result.fold<Either<String, AccountStatusChange>>(
      (error) {
        emit(state.finishTask());
        return Left(error);
      },
      (change) {
        _mutation++;
        emit(state.finishTask(
          user: state.user.copyWith(accountStatus: change.status),
          statusChange: change,
          changed: true,
        ));
        return Right(change);
      },
    );
  }

  /// Why admin access cannot be granted ([isAdmin] true) or revoked now, or
  /// null when it can.
  String ? roleBlockedReason(bool isAdmin) {
    var current = state;
    if (current.isBusy) return _busy;
    if (!current.identityLoaded) return _checkingIdentity;
    if (current.isDeleted) return _deleted;
    if (current.isSelf) return "You can't change your own admin access.";
    if (current.user.isAdmin == isAdmin) {
      return isAdmin ? 'This user is already an admin.' : 'This user is not an admin.';
    }
    if (isAdmin && current.user.accountStatus != AccountStatus.active) {
      return 'Restore full access to this account before granting admin access.';
    }
    return null;
  }

  /// Grants or revokes admin access; returns whether the user is an admin
  /// afterwards.
  Future<Either<String, bool>> setAdminRole(bool isAdmin) async {
    var blocked = roleBlockedReason(isAdmin);
    if (blocked != null) return Left(blocked);

    var userId = state.user.userId;
    _mutation++;
    emit(state.startTask(AdminUserTask.role));

    Either<String, bool> result;
    try {
      result = await sl<SetAdminRoleUseCase>().call(
        params: SetAdminRoleParams(userId: userId, isAdmin: isAdmin),
      );
    } catch (_) {
      result = const Left(_saveError);
    }
    if (isClosed) return result;

    return result.fold<Either<String, bool>>(
      (error) {
        emit(state.finishTask());
        return Left(error);
      },
      (admin) {
        _mutation++;
        emit(state.finishTask(user: state.user.copyWith(isAdmin: admin), changed: true));
        return Right(admin);
      },
    );
  }

  /// Why the account cannot be deleted now, or null when it can.
  String ? deleteBlockedReason() {
    var current = state;
    if (current.isBusy) return _busy;
    if (!current.identityLoaded) return _checkingIdentity;
    if (current.isDeleted) return 'This account was already deleted.';
    if (current.isSelf) return "You can't delete your own account.";
    if (current.user.isAdmin) return 'Revoke admin access before deleting this account.';
    return null;
  }

  /// Deletes the sign-in account, profile, cart and favorites (orders are
  /// kept). Returns the success message to show.
  Future<Either<String, String>> deleteAccount() async {
    var blocked = deleteBlockedReason();
    if (blocked != null) return Left(blocked);

    var userId = state.user.userId;
    _mutation++;
    emit(state.startTask(AdminUserTask.delete));

    Either<String, String> result;
    try {
      result = await sl<DeleteUserUseCase>().call(params: userId);
    } catch (_) {
      result = const Left('Could not delete the account. Check your connection and try again.');
    }
    if (isClosed) return result;

    return result.fold<Either<String, String>>(
      (error) {
        emit(state.finishTask());
        return Left(error);
      },
      (message) {
        _mutation++;
        emit(state.finishTask(
          user: state.user.copyWith(accountStatus: AccountStatus.deleted),
          changed: true,
        ));
        return Right(message);
      },
    );
  }

  /// Shows the profile saved by the edit dialog.
  void profileSaved(AdminUserEntity user) {
    if (user.userId != state.user.userId) return;
    _mutation++;
    emit(state.copyWith(user: user, changed: true));
  }

  /// Records a change made from this screen on another one (an order
  /// status), so the users list hears about it when the screen closes.
  void markChanged() {
    if (state.changed) return;
    emit(state.copyWith(changed: true));
  }

  static bool _differs(AdminUserEntity a, AdminUserEntity b) {
    return a.firstName != b.firstName ||
      a.lastName != b.lastName ||
      a.email != b.email ||
      a.gender != b.gender ||
      a.age != b.age ||
      a.image != b.image ||
      a.accountStatus != b.accountStatus ||
      a.isAdmin != b.isAdmin;
  }
}
