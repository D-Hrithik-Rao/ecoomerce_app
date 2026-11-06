import 'package:babli_fashion/domain/admin/entities/admin_order.dart';

abstract class AdminUserOrdersState {
  const AdminUserOrdersState();
}

class AdminUserOrdersLoading extends AdminUserOrdersState {
  const AdminUserOrdersLoading();
}

class AdminUserOrdersLoaded extends AdminUserOrdersState {
  /// The user's orders, newest first.
  final List<AdminOrderEntity> orders;
  const AdminUserOrdersLoaded({required this.orders});
}

class AdminUserOrdersFailure extends AdminUserOrdersState {
  final String errorMessage;
  const AdminUserOrdersFailure({required this.errorMessage});
}
