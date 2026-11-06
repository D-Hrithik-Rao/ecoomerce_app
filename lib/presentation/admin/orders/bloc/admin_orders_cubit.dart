import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_order_filter.dart';
import 'admin_orders_state.dart';

class AdminOrdersCubit extends Cubit<AdminOrdersState> {
  AdminOrdersCubit({AdminOrderFilter filter = const AdminOrderFilter()})
    : super(AdminOrdersLoading(filter: filter));

  static const _loadError = 'Could not load orders. Check your connection and try again.';

  /// Only the latest request may update the state.
  int _request = 0;

  /// Loads every customer's orders. While orders are on screen they stay
  /// visible during the reload, and a failure is returned (for a snackbar)
  /// instead of replacing the list. Returns null otherwise.
  Future<String ?> load() async {
    var request = ++_request;
    if (state is AdminOrdersFailure) {
      emit(AdminOrdersLoading(filter: state.filter));
    }

    Either<String, List<AdminOrderEntity>> result;
    try {
      result = await sl<GetAdminOrdersUseCase>().call();
    } catch (_) {
      result = const Left(_loadError);
    }
    if (isClosed || request != _request) return null;

    return result.fold<String ?>(
      (error) {
        if (state is AdminOrdersLoaded) return error;
        emit(AdminOrdersFailure(filter: state.filter, errorMessage: error));
        return null;
      },
      (orders) {
        emit(AdminOrdersLoaded.from(orders, state.filter));
        return null;
      },
    );
  }

  void search(String query) => applyFilter(state.filter.withQuery(query));

  void setStatus({OrderStage ? stage, bool openOnly = false}) {
    applyFilter(state.filter.withStatus(stage: stage, openOnly: openOnly));
  }

  void setDateRange(DateTime ? from, DateTime ? to) {
    applyFilter(state.filter.withDateRange(from, to));
  }

  void clearDateRange() => applyFilter(state.filter.withDateRange(null, null));

  void clearFilters() => applyFilter(const AdminOrderFilter());

  void applyFilter(AdminOrderFilter filter) {
    var current = state;
    if (current is AdminOrdersLoaded) {
      emit(AdminOrdersLoaded.from(current.orders, filter));
    } else if (current is AdminOrdersFailure) {
      emit(AdminOrdersFailure(filter: filter, errorMessage: current.errorMessage));
    } else {
      emit(AdminOrdersLoading(filter: filter));
    }
  }

  /// Shows an order returned by the detail screen right away, before the
  /// list is reloaded.
  void replaceOrder(AdminOrderEntity updated) {
    var current = state;
    if (current is! AdminOrdersLoaded) return;
    var orders = [
      for (var order in current.orders)
        order.orderId == updated.orderId && order.userId == updated.userId ? updated : order,
    ];
    emit(AdminOrdersLoaded.from(orders, current.filter));
  }
}
