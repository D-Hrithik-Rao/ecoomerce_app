import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/usecases/get_current_user_id.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_user_filter.dart';
import 'admin_users_state.dart';

class AdminUsersCubit extends Cubit<AdminUsersState> {
  AdminUsersCubit() : super(const AdminUsersLoading(filter: AdminUserFilter()));

  static const _loadError = 'Could not load users. Check your connection and try again.';

  /// Only the latest request may update the state.
  int _request = 0;

  /// Uid of the signed-in admin, read once.
  String ? _currentUserId;
  bool _identityLoaded = false;

  /// Loads every registered user. While users are on screen they stay
  /// visible during the reload, and a failure is returned (for a snackbar)
  /// instead of replacing the list. Returns null otherwise.
  Future<String ?> load() async {
    var request = ++_request;
    if (state is AdminUsersFailure) {
      emit(AdminUsersLoading(filter: state.filter));
    }

    if (!_identityLoaded) {
      try {
        _currentUserId = await sl<GetCurrentUserIdUseCase>().call();
      } catch (_) {
        _currentUserId = null;
      }
      _identityLoaded = true;
      if (isClosed) return null;
    }

    Either<String, List<AdminUserEntity>> result;
    try {
      result = await sl<GetAdminUsersUseCase>().call();
    } catch (_) {
      result = const Left(_loadError);
    }
    if (isClosed || request != _request) return null;

    return result.fold<String ?>(
      (error) {
        if (state is AdminUsersLoaded) return error;
        emit(AdminUsersFailure(filter: state.filter, errorMessage: error));
        return null;
      },
      (users) {
        emit(AdminUsersLoaded.from(users, state.filter, currentUserId: _currentUserId));
        return null;
      },
    );
  }

  void search(String query) => applyFilter(state.filter.withQuery(query));

  void setStatus(AccountStatus ? status) => applyFilter(state.filter.withStatus(status));

  void setRole(AdminUserRoleFilter role) => applyFilter(state.filter.withRole(role));

  void clearFilters() => applyFilter(const AdminUserFilter());

  void applyFilter(AdminUserFilter filter) {
    var current = state;
    if (current is AdminUsersLoaded) {
      emit(AdminUsersLoaded.from(current.users, filter, currentUserId: current.currentUserId));
    } else if (current is AdminUsersFailure) {
      emit(AdminUsersFailure(filter: filter, errorMessage: current.errorMessage));
    } else {
      emit(AdminUsersLoading(filter: filter));
    }
  }
}
