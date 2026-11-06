import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_order_detail_state.dart';

class AdminOrderDetailCubit extends Cubit<AdminOrderDetailState> {
  AdminOrderDetailCubit(AdminOrderEntity order) : super(AdminOrderDetailState(
    order: order,
    priceCheck: order.priceAudit == null ? PriceCheckStatus.notLoaded : PriceCheckStatus.loaded,
  ));

  static const _updateError = 'Could not update the order. Check your connection and try again.';
  static const _reloadError = 'Could not reload the order. Check your connection and try again.';

  /// Increments when a status update starts, so a reload that was already
  /// running cannot overwrite the newer order.
  int _mutation = 0;

  /// Increments on every reload; only the latest one may update the state.
  int _reload = 0;

  /// Moves the order to [next] (validated by [UpdateOrderStageUseCase]) and
  /// returns the updated order or a user-facing error.
  Future<Either<String, AdminOrderEntity>> moveTo(OrderStage next, {String ? cancelReason}) async {
    if (state.isUpdating) {
      return const Left('A status update is already in progress.');
    }
    var order = state.order;
    if (!OrderStageFlow.canTransition(order.stage, next)) {
      return Left(
        'This order is ${order.stage.label.toLowerCase()} and cannot be moved to '
        '${next.label.toLowerCase()}. Reload it to see its current status.'
      );
    }

    _mutation++;
    emit(AdminOrderDetailState(
      order: order,
      updatingTo: next,
      changed: state.changed,
      priceCheck: state.priceCheck,
    ));

    Either<String, AdminOrderEntity> result;
    try {
      result = await sl<UpdateOrderStageUseCase>().call(
        params: UpdateOrderStageParams(order: order, next: next, cancelReason: cancelReason),
      );
    } catch (_) {
      result = const Left(_updateError);
    }
    if (isClosed) return result;

    return result.fold<Either<String, AdminOrderEntity>>(
      (error) {
        // A reload that was running is discarded because of this update.
        var priceCheck = state.priceCheck == PriceCheckStatus.loading
          ? PriceCheckStatus.notLoaded
          : state.priceCheck;
        emit(AdminOrderDetailState(order: state.order, changed: state.changed, priceCheck: priceCheck));
        return Left(error);
      },
      (updated) {
        var merged = _keepCustomer(updated, order);
        // The status update reads the price check along with the order.
        emit(AdminOrderDetailState(order: merged, changed: true, priceCheck: PriceCheckStatus.loaded));
        return Right(merged);
      },
    );
  }

  /// Reads the order from Firestore, with its server price check: once when
  /// the screen opens (orders from a list do not include the check) and
  /// whenever the admin reloads, e.g. after another admin changed it.
  /// Returns a user-facing error, or null on success.
  Future<String ?> reload() async {
    if (state.isUpdating) return null;
    var mutation = _mutation;
    var request = ++_reload;
    var order = state.order;
    if (state.priceCheck == PriceCheckStatus.notLoaded) {
      emit(AdminOrderDetailState(order: order, changed: state.changed, priceCheck: PriceCheckStatus.loading));
    }

    Either<String, AdminOrderEntity> result;
    try {
      result = await sl<GetAdminOrderUseCase>().call(
        params: GetAdminOrderParams(userId: order.userId, orderId: order.orderId),
      );
    } catch (_) {
      result = const Left(_reloadError);
    }
    if (isClosed || mutation != _mutation || request != _reload || state.isUpdating) return null;

    return result.fold<String ?>(
      (error) {
        if (state.priceCheck == PriceCheckStatus.loading) {
          emit(AdminOrderDetailState(
            order: state.order,
            changed: state.changed,
            priceCheck: PriceCheckStatus.notLoaded,
          ));
        }
        return error;
      },
      (fresh) {
        var current = state.order;
        var differs = fresh.stage != current.stage ||
          fresh.code != current.code ||
          fresh.updatedAt != current.updatedAt ||
          fresh.cancelReason != current.cancelReason;
        emit(AdminOrderDetailState(
          order: fresh,
          changed: state.changed || differs,
          priceCheck: PriceCheckStatus.loaded,
        ));
        return null;
      },
    );
  }

  /// A status update never changes the customer, so keep the joined name and
  /// email if the returned order comes back without them.
  AdminOrderEntity _keepCustomer(AdminOrderEntity updated, AdminOrderEntity previous) {
    if (updated.customerName != null || updated.customerEmail != null) return updated;
    if (updated.userId != previous.userId) return updated;
    return updated.copyWith(
      customerName: previous.customerName,
      customerEmail: previous.customerEmail,
    );
  }
}
