import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_user_orders_state.dart';

/// Order history of one user (`Users/{userId}/Orders`).
class AdminUserOrdersCubit extends Cubit<AdminUserOrdersState> {
  final String userId;

  AdminUserOrdersCubit({required this.userId}) : super(const AdminUserOrdersLoading());

  static const _loadError = "Could not load this user's orders. Check your connection and try again.";

  /// Only the latest request may update the state.
  int _request = 0;

  /// Loads the orders. While orders are on screen they stay visible during
  /// the reload, and a failure is returned (for a snackbar) instead of
  /// replacing them. Returns null otherwise.
  Future<String ?> load() async {
    var request = ++_request;
    if (state is AdminUserOrdersFailure) {
      emit(const AdminUserOrdersLoading());
    }

    Either<String, List<AdminOrderEntity>> result;
    try {
      result = await sl<GetUserOrdersUseCase>().call(params: userId);
    } catch (_) {
      result = const Left(_loadError);
    }
    if (isClosed || request != _request) return null;

    return result.fold<String ?>(
      (error) {
        if (state is AdminUserOrdersLoaded) return error;
        emit(AdminUserOrdersFailure(errorMessage: error));
        return null;
      },
      (orders) {
        emit(AdminUserOrdersLoaded(orders: orders));
        return null;
      },
    );
  }

  /// Shows an order returned by the order detail screen right away, before
  /// the history is reloaded.
  void replaceOrder(AdminOrderEntity updated) {
    var current = state;
    if (current is! AdminUserOrdersLoaded) return;
    emit(AdminUserOrdersLoaded(orders: [
      for (var order in current.orders)
        order.orderId == updated.orderId && order.userId == updated.userId ? updated : order,
    ]));
  }
}
