import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_catalog_sync.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum AdminTab {
  overview,
  orders,
  products,
  users,
  categories,
  settings
}

/// Quick filters other screens (e.g. the overview) can open the product list with.
enum ProductQuickFilter {
  all,
  active,
  archived,
  lowStock,
  outOfStock
}

/// The sub-tabs of Settings another screen can open (e.g. the AMC banner).
enum SettingsSection {
  store,
  payments,
  amc
}

class AdminNavState {
  final AdminTab tab;

  /// Filter requested for the orders list; `null` shows every status (or
  /// only open orders when [ordersOpenOnly] is set).
  final OrderStage ? ordersFilter;

  /// Requested with `ordersFilter == null` to show only the orders that are
  /// still being fulfilled (placed, confirmed or shipped).
  final bool ordersOpenOnly;
  final ProductQuickFilter productsFilter;

  /// Increments on every filter request so lists can react even when the
  /// same filter is requested twice.
  final int filterRequest;

  /// Increments whenever a section changes store data (for example an order
  /// status), so the other sections reload the next time they are shown.
  final int dataRevision;

  /// Settings sub-tab requested with [AdminNavCubit.openSettings]; a new
  /// request increments [settingsRequest].
  final SettingsSection ? settingsSection;
  final int settingsRequest;

  const AdminNavState({
    required this.tab,
    this.ordersFilter,
    this.ordersOpenOnly = false,
    this.productsFilter = ProductQuickFilter.all,
    this.filterRequest = 0,
    this.dataRevision = 0,
    this.settingsSection,
    this.settingsRequest = 0,
  });
}

/// Selected admin section, shared by the shell's navigation and any screen
/// that links to another section.
class AdminNavCubit extends Cubit<AdminNavState> {
  AdminNavCubit() : super(const AdminNavState(tab: AdminTab.overview)) {
    // Product and category writes bump these counters; the overview and
    // orders sections then reload the next time they are shown.
    AdminCatalogSync.products.addListener(notifyDataChanged);
    AdminCatalogSync.categories.addListener(notifyDataChanged);
  }

  @override
  Future<void> close() {
    AdminCatalogSync.products.removeListener(notifyDataChanged);
    AdminCatalogSync.categories.removeListener(notifyDataChanged);
    return super.close();
  }

  void select(AdminTab tab) {
    if (tab == state.tab) return;
    emit(AdminNavState(
      tab: tab,
      ordersFilter: state.ordersFilter,
      ordersOpenOnly: state.ordersOpenOnly,
      productsFilter: state.productsFilter,
      filterRequest: state.filterRequest,
      dataRevision: state.dataRevision,
      settingsRequest: state.settingsRequest,
    ));
  }

  /// Opens the orders list filtered to [stage], or to every open order when
  /// [openOnly] is true (ignored when a [stage] is given).
  void openOrders({OrderStage ? stage, bool openOnly = false}) {
    emit(AdminNavState(
      tab: AdminTab.orders,
      ordersFilter: stage,
      ordersOpenOnly: stage == null && openOnly,
      productsFilter: state.productsFilter,
      filterRequest: state.filterRequest + 1,
      dataRevision: state.dataRevision,
      settingsRequest: state.settingsRequest,
    ));
  }

  void openProducts({ProductQuickFilter filter = ProductQuickFilter.all}) {
    emit(AdminNavState(
      tab: AdminTab.products,
      ordersFilter: state.ordersFilter,
      ordersOpenOnly: state.ordersOpenOnly,
      productsFilter: filter,
      filterRequest: state.filterRequest + 1,
      dataRevision: state.dataRevision,
      settingsRequest: state.settingsRequest,
    ));
  }

  /// Opens Settings on [section].
  void openSettings(SettingsSection section) {
    emit(AdminNavState(
      tab: AdminTab.settings,
      ordersFilter: state.ordersFilter,
      ordersOpenOnly: state.ordersOpenOnly,
      productsFilter: state.productsFilter,
      filterRequest: state.filterRequest,
      dataRevision: state.dataRevision,
      settingsSection: section,
      settingsRequest: state.settingsRequest + 1,
    ));
  }

  /// Call after changing store data (an order status, a product, a user...)
  /// so the other sections reload when they are shown again. Does not change
  /// the selected tab or any filter.
  void notifyDataChanged() {
    emit(AdminNavState(
      tab: state.tab,
      ordersFilter: state.ordersFilter,
      ordersOpenOnly: state.ordersOpenOnly,
      productsFilter: state.productsFilter,
      filterRequest: state.filterRequest,
      dataRevision: state.dataRevision + 1,
      settingsRequest: state.settingsRequest,
    ));
  }
}
