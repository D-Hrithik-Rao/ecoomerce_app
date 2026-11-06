import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';

/// Whether the screen knows the order's server price check
/// ([AdminOrderEntity.priceAudit]). Orders handed over from a list never
/// include it, so the screen reads the order once when it opens.
enum PriceCheckStatus {
  /// Not read on this screen yet, or the last read failed.
  notLoaded,
  loading,

  /// The order was read on this screen (or returned by a status update), so
  /// a null `priceAudit` means there is no price check.
  loaded
}

class AdminOrderDetailState {
  final AdminOrderEntity order;

  /// Stage being saved; `null` while no status update is running.
  final OrderStage ? updatingTo;

  /// True once the order changed while the screen was open, so the screen
  /// returns the updated order to the page that opened it.
  final bool changed;

  final PriceCheckStatus priceCheck;

  const AdminOrderDetailState({
    required this.order,
    this.updatingTo,
    this.changed = false,
    this.priceCheck = PriceCheckStatus.notLoaded,
  });

  bool get isUpdating => updatingTo != null;
}
