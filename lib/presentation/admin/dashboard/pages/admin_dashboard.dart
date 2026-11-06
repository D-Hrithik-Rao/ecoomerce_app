import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/common/widgets/branding/branding_widgets.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/orders/pages/admin_order_detail.dart';
import 'package:babli_fashion/presentation/admin/orders/widgets/admin_order_tile.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_editor.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_overview_cubit.dart';
import '../bloc/admin_overview_state.dart';
import '../widgets/admin_metric_grid.dart';
import '../widgets/order_stage_breakdown.dart';
import '../widgets/recent_product_row.dart';

const _orderValueCaption = 'From order records · items only, excl. shipping · not payment-verified';

/// Store overview: key metrics, order value, orders by status, recent orders
/// and recently added products, computed from the live Firestore data.
class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminOverviewCubit()..load(),
      child: const _AdminOverviewView(),
    );
  }
}

class _AdminOverviewView extends StatefulWidget {
  const _AdminOverviewView();

  @override
  State<_AdminOverviewView> createState() => _AdminOverviewViewState();
}

class _AdminOverviewViewState extends State<_AdminOverviewView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();

  /// Last [AdminNavState.dataRevision] the overview reloaded for.
  late int _seenRevision;

  /// True while an order or product page opened from the overview is shown.
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _seenRevision = context.read<AdminNavCubit>().state.dataRevision;
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BlocListener<AdminNavCubit, AdminNavState>(
      listenWhen: (previous, current) =>
        previous.dataRevision != current.dataRevision || previous.tab != current.tab,
      listener: (context, nav) => _reloadIfStale(nav),
      child: Scaffold(
        appBar: AdminAppBar(
          title: 'Overview',
          actions: [
            BlocBuilder<AdminOverviewCubit, AdminOverviewState>(
              builder: (context, state) => IconButton(
                tooltip: 'Refresh',
                onPressed: state is AdminOverviewLoading ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          ],
        ),
        body: BlocBuilder<AdminOverviewCubit, AdminOverviewState>(
          builder: (context, state) {
            if (state is AdminOverviewLoaded) {
              return RefreshIndicator(
                key: _refreshKey,
                color: palette.primary,
                backgroundColor: palette.secondBackground,
                onRefresh: _load,
                child: _OverviewContent(
                  stats: state.stats,
                  onOpenOrder: _openOrder,
                  onOpenProduct: _openProduct,
                ),
              );
            }
            if (state is AdminOverviewFailure) {
              return AdminErrorView(message: state.errorMessage, onRetry: _load);
            }
            return const AdminLoadingView(message: 'Loading store overview…');
          },
        ),
      ),
    );
  }

  /// Reloads when another section changed data, as soon as this tab shows.
  void _reloadIfStale(AdminNavState nav) {
    if (nav.tab != AdminTab.overview || nav.dataRevision == _seenRevision) return;
    _seenRevision = nav.dataRevision;
    _refresh();
  }

  Future<void> _openOrder(AdminOrderEntity order) async {
    // Ignores a second tap while a page is opening.
    if (_opening) return;
    _opening = true;
    AdminOrderEntity ? updated;
    try {
      updated = await AdminOrderDetailPage.open(context, order);
    } finally {
      _opening = false;
    }
    if (updated == null || !mounted) return;
    var nav = context.read<AdminNavCubit>();
    nav.notifyDataChanged();
    _seenRevision = nav.state.dataRevision;
    await _refresh();
  }

  /// Opens a recently added product in the editor and reloads the overview
  /// after a save. The Products and Categories sections pick up the change
  /// themselves (the editor reports it through AdminCatalogSync).
  Future<void> _openProduct(ProductEntity product) async {
    // Ignores a second tap while a page is opening.
    if (_opening) return;
    _opening = true;
    bool ? saved;
    try {
      var nav = context.read<AdminNavCubit>();
      saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          // Pushed routes do not inherit the shell's navigation cubit, which
          // the editor's "Open Categories" link needs.
          builder: (_) => BlocProvider.value(
            value: nav,
            child: AdminProductEditorPage(product: product),
          ),
        ),
      );
    } finally {
      _opening = false;
    }
    if (saved != true || !mounted) return;
    await _refresh();
  }

  /// Reload with the pull-to-refresh indicator when metrics are on screen.
  Future<void> _refresh() async {
    var indicator = _refreshKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _load();
    }
  }

  Future<void> _load() async {
    var error = await context.read<AdminOverviewCubit>().load();
    if (!mounted) return;
    if (error != null) showAdminMessage(context, error, isError: true);
  }
}

class _OverviewContent extends StatelessWidget {
  final DashboardStatsEntity stats;
  final ValueChanged<AdminOrderEntity> onOpenOrder;
  final ValueChanged<ProductEntity> onOpenProduct;

  const _OverviewContent({
    required this.stats,
    required this.onOpenOrder,
    required this.onOpenProduct,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.maxWidth;
        var nav = context.read<AdminNavCubit>();
        var gutter = width >= 640 ? 24.0 : 16.0;
        var horizontal = width > 1280 + gutter * 2 ? (width - 1280) / 2 : gutter;
        var columns = width >= 1000 ? 4 : (width >= 640 ? 3 : 2);

        var breakdown = OrderStageBreakdown(
          stats: stats,
          onSelect: (stage) => nav.openOrders(stage: stage),
        );
        var recentOrders = _recentOrders(context, nav);
        var recentProducts = _recentProducts(context, nav);

        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 32),
          children: [
            const _BusinessHeader(),
            const SizedBox(height: 12),
            _UpdatedCaption(generatedAt: stats.generatedAt),
            const SizedBox(height: 16),
            const _GroupTitle(title: 'Store at a glance'),
            const SizedBox(height: 10),
            AdminMetricGrid(columns: columns, children: _metrics(context, nav)),
            const SizedBox(height: 24),
            _GroupTitle(
              title: 'Order value',
              trailing: IconButton(
                tooltip: 'About order value',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.info_outline_rounded, color: context.palette.iconMuted),
                onPressed: () => _explainOrderValue(context),
              ),
            ),
            const SizedBox(height: 6),
            AdminMetricGrid(columns: width >= 640 ? 2 : 1, children: _orderValues(context, nav)),
            const SizedBox(height: 24),
            if (width >= 1000)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        recentOrders,
                        const SizedBox(height: 16),
                        recentProducts,
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: breakdown),
                ],
              )
            else ...[
              breakdown,
              const SizedBox(height: 16),
              recentOrders,
              const SizedBox(height: 16),
              recentProducts,
            ],
            const SizedBox(height: 16),
            const CopyrightFooter(),
          ],
        );
      },
    );
  }

  List<Widget> _metrics(BuildContext context, AdminNavCubit nav) {
    var palette = context.palette;
    return [
      StatCard(
        label: 'Registered users',
        value: '${stats.totalUsers}',
        icon: Icons.people_outline_rounded,
        accent: palette.info,
        onTap: () => nav.select(AdminTab.users),
      ),
      StatCard(
        label: 'Products',
        value: '${stats.totalProducts}',
        icon: Icons.inventory_2_outlined,
        accent: palette.primary,
        caption: '${stats.archivedProducts} archived',
        onTap: () => nav.openProducts(),
      ),
      StatCard(
        label: 'Total orders',
        value: '${stats.totalOrders}',
        icon: Icons.receipt_long_outlined,
        accent: palette.primary,
        onTap: () => nav.openOrders(),
      ),
      StatCard(
        label: 'Pending orders',
        value: '${stats.pendingOrders}',
        icon: Icons.pending_actions_rounded,
        accent: palette.warning,
        caption: 'Placed, confirmed or shipped',
        onTap: () => nav.openOrders(openOnly: true),
      ),
      StatCard(
        label: 'Completed orders',
        value: '${stats.completedOrders}',
        icon: Icons.task_alt_rounded,
        accent: palette.success,
        caption: 'Delivered',
        onTap: () => nav.openOrders(stage: OrderStage.delivered),
      ),
      StatCard(
        label: 'Cancelled',
        value: '${stats.cancelledOrders}',
        icon: Icons.cancel_outlined,
        accent: palette.danger,
        onTap: () => nav.openOrders(stage: OrderStage.cancelled),
      ),
      StatCard(
        label: 'Low stock',
        value: '${stats.lowStockProducts}',
        icon: Icons.trending_down_rounded,
        accent: palette.warning,
        caption: '${AdminConfig.lowStockThreshold} or fewer units left',
        onTap: () => nav.openProducts(filter: ProductQuickFilter.lowStock),
      ),
      StatCard(
        label: 'Out of stock',
        value: '${stats.outOfStockProducts}',
        icon: Icons.remove_shopping_cart_outlined,
        accent: palette.danger,
        caption: 'Tracked stock at zero',
        onTap: () => nav.openProducts(filter: ProductQuickFilter.outOfStock),
      ),
    ];
  }

  List<Widget> _orderValues(BuildContext context, AdminNavCubit nav) {
    var palette = context.palette;
    return [
      StatCard(
        label: 'Open order value',
        value: AdminFormat.currency(stats.openOrderValue),
        icon: Icons.hourglass_top_rounded,
        accent: palette.info,
        caption: _orderValueCaption,
        onTap: () => nav.openOrders(openOnly: true),
      ),
      StatCard(
        label: 'Delivered order value',
        value: AdminFormat.currency(stats.deliveredOrderValue),
        icon: Icons.inventory_rounded,
        accent: palette.success,
        caption: _orderValueCaption,
        onTap: () => nav.openOrders(stage: OrderStage.delivered),
      ),
    ];
  }

  Widget _recentOrders(BuildContext context, AdminNavCubit nav) {
    var orders = stats.recentOrders;
    return AdminSection(
      title: 'Recent orders',
      trailing: _ViewAllButton(onPressed: () => nav.openOrders()),
      child: orders.isEmpty
        ? const _InlineEmpty(
            icon: Icons.receipt_long_outlined,
            message: 'No orders yet. Orders customers place in the app will appear here.',
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < orders.length; i++) ...[
                if (i > 0) const Divider(),
                AdminOrderTile(
                  order: orders[i],
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onTap: () => onOpenOrder(orders[i]),
                ),
              ],
            ],
          ),
    );
  }

  Widget _recentProducts(BuildContext context, AdminNavCubit nav) {
    var products = stats.recentProducts;
    return AdminSection(
      title: 'Recently added products',
      trailing: _ViewAllButton(onPressed: () => nav.openProducts()),
      child: products.isEmpty
        ? const _InlineEmpty(
            icon: Icons.inventory_2_outlined,
            message: 'No products yet. Add products in the Products tab.',
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < products.length; i++) ...[
                if (i > 0) const Divider(),
                RecentProductRow(
                  product: products[i],
                  onTap: () => onOpenProduct(products[i]),
                ),
              ],
            ],
          ),
    );
  }

  Future<void> _explainOrderValue(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('About order value'),
        content: const SingleChildScrollView(
          child: Text(
            'These amounts add up the order total recorded when each order was placed: items '
            'only, without shipping or the COD charge. They come from the order records the customer '
            'app writes at checkout and are not verified against payments. The app does not '
            'collect online payments, so they are not revenue.\n\n'
            'Open order value covers placed, confirmed and shipped orders; delivered order value '
            'covers delivered orders. Cancelled orders are not included.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}

/// The business name and logo (`Public/profile`), or the bundled ones.
class _BusinessHeader extends StatelessWidget {
  const _BusinessHeader();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BrandingBuilder(
      builder: (context, branding) => Row(
        children: [
          Container(
            height: 44,
            width: 44,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              // The bundled logo is white artwork made for the brand color.
              color: branding.businessLogoUrl.isEmpty ? palette.brandBackground : palette.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: const BrandLogo(height: 32, width: 32),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              branding.businessName,
              key: const ValueKey('admin-business-name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdatedCaption extends StatelessWidget {
  final DateTime generatedAt;
  const _UpdatedCaption({required this.generatedAt});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Row(
      children: [
        Icon(Icons.schedule_rounded, size: 14, color: palette.textMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Updated ${AdminFormat.dateTime(generatedAt)}',
            style: TextStyle(color: palette.textMuted, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _GroupTitle extends StatelessWidget {
  final String title;
  final Widget ? trailing;

  const _GroupTitle({required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                color: context.palette.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Compact "View all" link for a section's title row: no extra tap-target
/// padding, so the title sits where it does in sections with a text trailing.
class _ViewAllButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _ViewAllButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: onPressed,
      child: const Text('View all'),
    );
  }
}

class _InlineEmpty extends StatelessWidget {
  final IconData icon;
  final String message;

  const _InlineEmpty({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: palette.iconMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: TextStyle(color: palette.textMuted)),
          ),
        ],
      ),
    );
  }
}
