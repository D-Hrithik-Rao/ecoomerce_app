import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_products_state.dart';
import '../helpers/product_filters.dart';
import 'admin_form_theme.dart';
import '../../widgets/admin_responsive_list.dart';
import 'empty_products_actions.dart';
import '../../widgets/filter_controls.dart';
import 'inventory_tile.dart';

/// Inventory tab: products sorted by stock (lowest first, untracked last)
/// with quick stock controls.
class ProductInventoryTab extends StatelessWidget {
  final AdminProductsLoaded state;
  final InventoryFilters filters;
  final TextEditingController searchController;
  final ValueChanged<InventoryFilters> onFiltersChanged;
  final VoidCallback onClearFilters;
  final Future<void> Function() onRefresh;
  final VoidCallback onAdd;

  /// Opens the bulk upload (offered when there are no products).
  final VoidCallback ? onImport;
  final ValueChanged<ProductEntity> onOpen;
  final void Function(ProductEntity product, InventoryAction action) onAction;

  const ProductInventoryTab({
    required this.state,
    required this.filters,
    required this.searchController,
    required this.onFiltersChanged,
    required this.onClearFilters,
    required this.onRefresh,
    required this.onAdd,
    this.onImport,
    required this.onOpen,
    required this.onAction,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var scope = inventoryScope(state.products, filters);
    var products = sortByStock(scope.where((product) => matchesStock(product, filters.stock)));
    int count(StockFilter filter) => scope.where((product) => matchesStock(product, filter)).length;

    Widget content;
    if (state.products.isEmpty) {
      content = LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: AdminEmptyView(
                icon: Icons.warehouse_outlined,
                title: 'No products yet',
                message: 'Add a product to start tracking its stock.',
                action: EmptyProductsActions(onAdd: onAdd, onImport: onImport),
              ),
            ),
          ],
        ),
      );
    } else {
      content = AdminResponsiveList(
        header: [
          const AdminNotice(
            icon: Icons.inventory_outlined,
            message: 'Products with ${AdminConfig.lowStockThreshold} or fewer units are flagged as low stock. '
              'Stock is for inventory tracking only: the store\'s checkout does not block purchases when stock runs out.',
          ),
          const SizedBox(height: 12),
          AdminSearchField(
            controller: searchController,
            hint: 'Search by title or SKU',
            onChanged: (value) => onFiltersChanged(filters.copyWith(query: value)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var filter in StockFilter.values)
                ChoiceChip(
                  label: Text('${filter.label} (${count(filter)})'),
                  selected: filters.stock == filter,
                  onSelected: (_) => onFiltersChanged(filters.copyWith(stock: filter)),
                ),
              FilterChip(
                label: const Text('Include archived'),
                selected: filters.includeArchived,
                onSelected: (value) => onFiltersChanged(filters.copyWith(includeArchived: value)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ResultCountRow(
            text: '${AdminFormat.plural(products.length, 'product')} · lowest stock first',
            onClear: filters.isActive ? onClearFilters : null,
          ),
          const SizedBox(height: 4),
        ],
        itemCount: products.length,
        empty: Padding(
          padding: const EdgeInsets.only(top: 24),
          child: AdminEmptyView(
            icon: filters.stock == StockFilter.all ? Icons.search_off_rounded : Icons.check_circle_outline_rounded,
            title: _emptyTitle(),
            message: filters.includeArchived
              ? 'Nothing matches the current filters.'
              : 'Nothing matches the current filters. Archived products are hidden unless "Include archived" is on.',
            action: OutlinedButton.icon(
              onPressed: onClearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Clear filters'),
            ),
          ),
        ),
        itemBuilder: (context, index) {
          var product = products[index];
          return InventoryTile(
            product: product,
            categoryTitle: state.categoryTitle(product.categoryId),
            busy: state.busyIds.contains(product.productId),
            onOpen: () => onOpen(product),
            onAction: (action) => onAction(product, action),
          );
        },
      );
    }

    return RefreshIndicator(
      color: palette.primary,
      backgroundColor: palette.secondBackground,
      onRefresh: onRefresh,
      child: content,
    );
  }

  String _emptyTitle() {
    if (filters.query.trim().isNotEmpty) return 'No matching products';
    switch (filters.stock) {
      case StockFilter.low:
        return 'No low-stock products';
      case StockFilter.outOfStock:
        return 'Nothing is out of stock';
      case StockFilter.notTracked:
        return 'Every product is tracked';
      case StockFilter.all:
        return 'No matching products';
    }
  }
}
