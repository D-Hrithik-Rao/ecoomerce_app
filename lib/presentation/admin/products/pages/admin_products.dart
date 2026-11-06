import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:dartz/dartz.dart' show Either;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_products_cubit.dart';
import '../bloc/admin_products_state.dart';
import '../helpers/admin_nav_lookup.dart';
import '../helpers/product_filters.dart';
import '../widgets/admin_form_theme.dart';
import '../widgets/admin_product_tile.dart';
import '../../widgets/admin_responsive_list.dart';
import '../widgets/inventory_tile.dart';
import '../widgets/product_catalog_tab.dart';
import '../widgets/product_inventory_tab.dart';
import '../widgets/stock_dialog.dart';
import 'admin_product_editor.dart';
import 'admin_product_import.dart';

enum _AddAction { product, bulkUpload }

/// Admin Products section: the catalog (search, filters, archive, delete)
/// and inventory (stock levels).
class AdminProductsPage extends StatelessWidget {
  const AdminProductsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminProductsCubit()..load(),
      child: const _AdminProductsView(),
    );
  }
}

class _AdminProductsView extends StatefulWidget {
  const _AdminProductsView();

  @override
  State<_AdminProductsView> createState() => _AdminProductsViewState();
}

class _AdminProductsViewState extends State<_AdminProductsView> with SingleTickerProviderStateMixin {
  static const _catalogTab = 0;
  static const _inventoryTab = 1;

  late final TabController _tabs = TabController(length: 2, vsync: this);
  final TextEditingController _catalogSearch = TextEditingController();
  final TextEditingController _inventorySearch = TextEditingController();
  CatalogFilters _catalogFilters = const CatalogFilters();
  InventoryFilters _inventoryFilters = const InventoryFilters();

  AdminProductsCubit get _cubit => context.read<AdminProductsCubit>();

  @override
  void initState() {
    super.initState();
    // Sections are built on their first visit, so apply the filter this
    // visit was opened with (e.g. "Low stock" from the overview).
    var nav = maybeAdminNav(context);
    if (nav != null && nav.state.tab == AdminTab.products) {
      _applyQuickFilter(nav.state.productsFilter, animate: false);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _catalogSearch.dispose();
    _inventorySearch.dispose();
    super.dispose();
  }

  void _applyQuickFilter(ProductQuickFilter filter, {bool animate = true}) {
    void showTab(int index) {
      if (_tabs.index == index) return;
      if (animate) {
        _tabs.animateTo(index);
      } else {
        _tabs.index = index;
      }
    }

    switch (filter) {
      case ProductQuickFilter.all:
      case ProductQuickFilter.active:
      case ProductQuickFilter.archived:
        _catalogSearch.clear();
        _catalogFilters = CatalogFilters(
          status: filter == ProductQuickFilter.active
            ? CatalogStatusFilter.active
            : filter == ProductQuickFilter.archived
              ? CatalogStatusFilter.archived
              : CatalogStatusFilter.all,
        );
        showTab(_catalogTab);
        break;
      case ProductQuickFilter.lowStock:
      case ProductQuickFilter.outOfStock:
        _inventorySearch.clear();
        _inventoryFilters = InventoryFilters(
          stock: filter == ProductQuickFilter.lowStock ? StockFilter.low : StockFilter.outOfStock,
        );
        showTab(_inventoryTab);
        break;
    }
  }

  void _clearCatalogFilters() {
    _catalogSearch.clear();
    setState(() => _catalogFilters = const CatalogFilters());
  }

  void _clearInventoryFilters() {
    _inventorySearch.clear();
    setState(() => _inventoryFilters = const InventoryFilters());
  }

  Future<void> _refresh() async {
    var error = await _cubit.refresh();
    if (!mounted || error == null) return;
    showAdminMessage(context, error, isError: true);
  }

  Future<void> _openEditor({ProductEntity ? product}) async {
    var nav = maybeAdminNav(context);
    var editor = AdminProductEditorPage(product: product);
    var saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => nav == null ? editor : BlocProvider.value(value: nav, child: editor),
      ),
    );
    if (saved == true && mounted) await _refresh();
  }

  /// Opens the bulk upload; refreshes the lists when it created or updated
  /// products (the page also reports the change through AdminCatalogSync).
  Future<void> _openImport() async {
    var nav = maybeAdminNav(context);
    const page = AdminProductImportPage();
    var imported = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => nav == null ? page : BlocProvider.value(value: nav, child: page),
      ),
    );
    if (imported == true && mounted) await _refresh();
  }

  void _showResult(Either<String, String> result, {bool showSuccess = true}) {
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (message) {
        if (showSuccess && message.isNotEmpty) showAdminMessage(context, message);
      },
    );
  }

  String _displayName(ProductEntity product) =>
    product.title.trim().isEmpty ? 'this product' : '"${product.title.trim()}"';

  Future<void> _onProductAction(ProductEntity product, ProductMenuAction action) async {
    var cubit = _cubit;
    var name = _displayName(product);
    switch (action) {
      case ProductMenuAction.edit:
        await _openEditor(product: product);
        break;
      case ProductMenuAction.archive:
        var confirmed = await showConfirmDialog(
          context,
          title: 'Archive product?',
          message: '$name will be hidden from the store listings and search. Customers who already '
            'have it in their bag or favorites can still order it. It stays in your catalog and past '
            'orders are not affected. Archiving can be undone: restore it at any time.',
          confirmLabel: 'Archive',
        );
        if (!confirmed || !mounted) return;
        _showResult(await cubit.setArchived(product, true));
        break;
      case ProductMenuAction.restore:
        _showResult(await cubit.setArchived(product, false));
        break;
      case ProductMenuAction.delete:
        var confirmed = await showConfirmDialog(
          context,
          title: 'Delete product?',
          message: '$name will be permanently deleted from the catalog. This cannot be undone. '
            'Past orders keep their own copy of the order details, so the product images are kept for them.\n\n'
            'To only hide it from customers, archive it instead: archiving can be reversed, deleting cannot.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!confirmed || !mounted) return;
        _showResult(await cubit.deleteProduct(product));
        break;
    }
  }

  Future<void> _onInventoryAction(ProductEntity product, InventoryAction action) async {
    var cubit = _cubit;
    var name = _displayName(product);
    var stock = product.stock;
    switch (action) {
      case InventoryAction.decrement:
        if (stock == null || stock <= 0) return;
        _showResult(await cubit.updateStock(product, stock - 1), showSuccess: false);
        break;
      case InventoryAction.increment:
        if (stock == null || stock >= maxStockValue) return;
        _showResult(await cubit.updateStock(product, stock + 1), showSuccess: false);
        break;
      case InventoryAction.setStock:
        var value = await showStockDialog(
          context,
          title: 'Set stock',
          message: 'How many units of $name do you have now?',
          initialValue: stock,
        );
        if (value == null || !mounted) return;
        _showResult(await cubit.updateStock(product, value));
        break;
      case InventoryAction.startTracking:
        var value = await showStockDialog(
          context,
          title: 'Track stock',
          message: 'How many units of $name do you have now? '
            'Stock is for inventory tracking only: checkout does not block purchases when it runs out.',
          confirmLabel: 'Start tracking',
        );
        if (value == null || !mounted) return;
        _showResult(await cubit.updateStock(product, value));
        break;
      case InventoryAction.stopTracking:
        var confirmed = await showConfirmDialog(
          context,
          title: 'Stop tracking stock?',
          message: 'The stock count for $name (${stock ?? 0}) will be cleared and it will show as "Not tracked".',
          confirmLabel: 'Stop tracking',
        );
        if (!confirmed || !mounted) return;
        _showResult(await cubit.updateStock(product, null));
        break;
    }
  }

  /// "Add product" and "Bulk upload". Below 360 dp they share one menu, so
  /// the app bar keeps room for its title.
  List<Widget> _addActions(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 360) {
      return [
        PopupMenuButton<_AddAction>(
          tooltip: 'Add products',
          icon: const Icon(Icons.add_rounded),
          onSelected: (action) => action == _AddAction.product ? _openEditor() : _openImport(),
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _AddAction.product,
              child: ListTile(
                leading: Icon(Icons.add_rounded),
                title: Text('Add product'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: _AddAction.bulkUpload,
              child: ListTile(
                leading: Icon(Icons.upload_file_rounded),
                title: Text('Bulk upload'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ];
    }
    return [
      IconButton(
        tooltip: 'Add product',
        icon: const Icon(Icons.add_rounded),
        onPressed: () => _openEditor(),
      ),
      IconButton(
        tooltip: 'Bulk upload',
        icon: const Icon(Icons.upload_file_rounded),
        onPressed: _openImport,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    Widget page = BlocBuilder<AdminProductsCubit, AdminProductsState>(
      builder: (context, state) {
        var refreshing = state is AdminProductsLoaded && state.refreshing;
        return Scaffold(
          appBar: AdminAppBar(
            title: 'Products',
            actions: [
              ..._addActions(context),
              IconButton(
                tooltip: 'Refresh',
                onPressed: state is AdminProductsLoading || refreshing ? null : _refresh,
                icon: refreshing ? const AdminSpinner() : const Icon(Icons.refresh_rounded),
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              tabs: const [
                Tab(text: 'Catalog'),
                Tab(text: 'Inventory'),
              ],
            ),
          ),
          body: AdminFormTheme(child: _body(state)),
        );
      },
    );

    var nav = maybeAdminNav(context);
    if (nav == null) return page;
    return MultiBlocListener(
      listeners: [
        // "View archived" / "Low stock" links from other sections.
        BlocListener<AdminNavCubit, AdminNavState>(
          bloc: nav,
          listenWhen: (previous, current) =>
            current.tab == AdminTab.products && previous.filterRequest != current.filterRequest,
          listener: (context, navState) =>
            setState(() => _applyQuickFilter(navState.productsFilter)),
        ),
        // Pick up catalog changes made elsewhere when the section is shown.
        BlocListener<AdminNavCubit, AdminNavState>(
          bloc: nav,
          listenWhen: (previous, current) =>
            current.tab == AdminTab.products && previous.tab != current.tab,
          listener: (context, navState) => _cubit.refreshIfStale(),
        ),
      ],
      child: page,
    );
  }

  Widget _body(AdminProductsState state) {
    if (state is AdminProductsLoadFailure) {
      return AdminErrorView(
        message: state.errorMessage,
        onRetry: () => _cubit.load(),
      );
    }
    if (state is! AdminProductsLoaded) {
      return const AdminLoadingView(message: 'Loading products…');
    }
    return TabBarView(
      controller: _tabs,
      children: [
        KeepAlivePage(
          child: ProductCatalogTab(
            state: state,
            filters: _catalogFilters,
            searchController: _catalogSearch,
            onFiltersChanged: (filters) => setState(() => _catalogFilters = filters),
            onClearFilters: _clearCatalogFilters,
            onRefresh: _refresh,
            onAdd: () => _openEditor(),
            onImport: _openImport,
            onOpen: (product) => _openEditor(product: product),
            onAction: _onProductAction,
          ),
        ),
        KeepAlivePage(
          child: ProductInventoryTab(
            state: state,
            filters: _inventoryFilters,
            searchController: _inventorySearch,
            onFiltersChanged: (filters) => setState(() => _inventoryFilters = filters),
            onClearFilters: _clearInventoryFilters,
            onRefresh: _refresh,
            onAdd: () => _openEditor(),
            onImport: _openImport,
            onOpen: (product) => _openEditor(product: product),
            onAction: _onInventoryAction,
          ),
        ),
      ],
    );
  }
}
