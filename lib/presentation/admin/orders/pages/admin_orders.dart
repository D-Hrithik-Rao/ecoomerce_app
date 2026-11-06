import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_order_filter.dart';
import '../bloc/admin_orders_cubit.dart';
import '../bloc/admin_orders_state.dart';
import '../widgets/admin_order_filters_bar.dart';
import '../widgets/admin_order_tile.dart';
import 'admin_order_detail.dart';

/// Every customer's orders with search, status and date filters. Opens with
/// the filter requested through [AdminNavCubit.openOrders] and follows later
/// requests while it stays alive in the admin shell.
class AdminOrdersPage extends StatelessWidget {
  const AdminOrdersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        var nav = context.read<AdminNavCubit>().state;
        return AdminOrdersCubit(
          filter: AdminOrderFilter(stage: nav.ordersFilter, openOnly: nav.ordersOpenOnly),
        )..load();
      },
      child: const _AdminOrdersView(),
    );
  }
}

class _AdminOrdersView extends StatefulWidget {
  const _AdminOrdersView();

  @override
  State<_AdminOrdersView> createState() => _AdminOrdersViewState();
}

class _AdminOrdersViewState extends State<_AdminOrdersView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  final _searchController = TextEditingController();

  /// Last [AdminNavState.dataRevision] this list reloaded for.
  late int _seenRevision;
  bool _openingOrder = false;

  @override
  void initState() {
    super.initState();
    _seenRevision = context.read<AdminNavCubit>().state.dataRevision;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<AdminNavCubit, AdminNavState>(
          listenWhen: (previous, current) =>
            previous.filterRequest != current.filterRequest && current.tab == AdminTab.orders,
          listener: (context, nav) => _applyNavFilter(nav),
        ),
        BlocListener<AdminNavCubit, AdminNavState>(
          listenWhen: (previous, current) =>
            previous.dataRevision != current.dataRevision || previous.tab != current.tab,
          listener: (context, nav) => _reloadIfStale(nav),
        ),
      ],
      child: Scaffold(
        appBar: AdminAppBar(
          title: 'Orders',
          actions: [
            BlocBuilder<AdminOrdersCubit, AdminOrdersState>(
              builder: (context, state) => IconButton(
                tooltip: 'Refresh',
                onPressed: state is AdminOrdersLoading ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          ],
        ),
        body: BlocBuilder<AdminOrdersCubit, AdminOrdersState>(
          builder: (context, state) {
            if (state is AdminOrdersLoaded) return _loaded(state);
            if (state is AdminOrdersFailure) {
              return AdminErrorView(message: state.errorMessage, onRetry: _load);
            }
            return const AdminLoadingView(message: 'Loading orders…');
          },
        ),
      ),
    );
  }

  /// The filters scroll with the results, so short screens (landscape, open
  /// keyboard) never run out of room.
  Widget _loaded(AdminOrdersLoaded state) {
    var palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.maxWidth;
        var inset = width > _maxContentWidth ? (width - _maxContentWidth) / 2 : 0.0;
        return RefreshIndicator(
          key: _refreshKey,
          color: palette.primary,
          backgroundColor: palette.secondBackground,
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (state.orders.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverToBoxAdapter(
                    child: AdminOrderFiltersBar(state: state, searchController: _searchController),
                  ),
                ),
              _results(state, inset: inset, wide: width >= 640),
            ],
          ),
        );
      },
    );
  }

  static const _maxContentWidth = 1000.0;

  Widget _results(AdminOrdersLoaded state, {required double inset, required bool wide}) {
    if (state.orders.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: AdminEmptyView(
            icon: Icons.receipt_long_outlined,
            title: 'No orders yet',
            message: 'Orders customers place in the app will appear here.',
          ),
        ),
      );
    }
    if (state.visibleOrders.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: AdminEmptyView(
            icon: Icons.search_off_rounded,
            title: 'No matching orders',
            message: 'No order matches the current search and filters.',
            action: OutlinedButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Clear filters'),
            ),
          ),
        ),
      );
    }
    var orders = state.visibleOrders;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(16 + inset, 4, 16 + inset, 24),
      sliver: SliverList.separated(
        itemCount: orders.length,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          var order = orders[index];
          return Card(
            key: ValueKey('${order.userId}/${order.orderId}'),
            clipBehavior: Clip.antiAlias,
            child: AdminOrderTile(
              order: order,
              showEmail: wide,
              onTap: () => _openOrder(order),
            ),
          );
        },
      ),
    );
  }

  void _clearFilters() {
    _searchController.clear();
    context.read<AdminOrdersCubit>().clearFilters();
  }

  /// A filter requested from another section (e.g. the overview) replaces
  /// the search, dates and status chosen here.
  void _applyNavFilter(AdminNavState nav) {
    _searchController.clear();
    context.read<AdminOrdersCubit>().applyFilter(
      AdminOrderFilter(stage: nav.ordersFilter, openOnly: nav.ordersOpenOnly),
    );
  }

  /// Reloads when another section changed data, as soon as this tab shows.
  void _reloadIfStale(AdminNavState nav) {
    if (nav.tab != AdminTab.orders || nav.dataRevision == _seenRevision) return;
    _seenRevision = nav.dataRevision;
    _refresh();
  }

  Future<void> _openOrder(AdminOrderEntity order) async {
    // Ignores a second tap while the detail page is opening.
    if (_openingOrder) return;
    _openingOrder = true;
    AdminOrderEntity ? updated;
    try {
      updated = await AdminOrderDetailPage.open(context, order);
    } finally {
      _openingOrder = false;
    }
    if (updated == null || !mounted) return;
    context.read<AdminOrdersCubit>().replaceOrder(updated);
    var nav = context.read<AdminNavCubit>();
    nav.notifyDataChanged();
    _seenRevision = nav.state.dataRevision;
    await _refresh();
  }

  /// Reload with the pull-to-refresh indicator when the list is on screen.
  Future<void> _refresh() async {
    var indicator = _refreshKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _load();
    }
  }

  Future<void> _load() async {
    var error = await context.read<AdminOrdersCubit>().load();
    if (!mounted) return;
    if (error != null) showAdminMessage(context, error, isError: true);
  }
}
