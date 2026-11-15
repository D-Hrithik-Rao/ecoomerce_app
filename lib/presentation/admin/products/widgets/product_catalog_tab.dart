import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_products_state.dart';
import '../helpers/product_filters.dart';
import 'admin_form_theme.dart';
import 'admin_product_tile.dart';
import '../../widgets/admin_responsive_list.dart';
import 'empty_products_actions.dart';
import '../../widgets/filter_controls.dart';

/// Catalog tab: search, category/status/stock filters and product tiles.
class ProductCatalogTab extends StatelessWidget {
  final AdminProductsLoaded state;
  final CatalogFilters filters;
  final TextEditingController searchController;
  final ValueChanged<CatalogFilters> onFiltersChanged;
  final VoidCallback onClearFilters;
  final Future<void> Function() onRefresh;
  final VoidCallback onAdd;

  /// Opens the bulk upload (offered when the catalog is empty).
  final VoidCallback ? onImport;
  final ValueChanged<ProductEntity> onOpen;
  final void Function(ProductEntity product, ProductMenuAction action) onAction;

  const ProductCatalogTab({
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
    var products = filterCatalog(state.products, filters);
    var total = state.products.length;

    Widget content;
    if (total == 0) {
      content = LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: AdminEmptyView(
                icon: Icons.inventory_2_outlined,
                title: 'No products yet',
                message: onImport == null
                  ? 'Products you add here appear in the store under their category.'
                  : 'Products you add here appear in the store under their category. '
                    'Add them one by one, or many at once from an Excel or CSV file.',
                action: EmptyProductsActions(onAdd: onAdd, onImport: onImport),
              ),
            ),
          ],
        ),
      );
    } else {
      var categoryOptions = [
        const FilterOption('', 'All categories'),
        for (var category in CategoryTree.topLevel(state.categories)) ...[
          FilterOption(category.categoryId, category.title),
          for (var child in CategoryTree.childrenOf(category.categoryId, state.categories))
            FilterOption(child.categoryId, '${category.title} › ${child.title}'),
        ],
      ];
      // Keep a filter on a category that no longer exists selectable.
      if (filters.categoryId.isNotEmpty &&
          !categoryOptions.any((option) => option.value == filters.categoryId)) {
        categoryOptions.add(FilterOption(filters.categoryId, state.categoryTitle(filters.categoryId)));
      }

      content = AdminResponsiveList(
        header: [
          if (state.categoriesError != null) ...[
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              message: 'Category names could not be loaded, so category ids are shown. ${state.categoriesError}',
            ),
            const SizedBox(height: 12),
          ],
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
              FilterMenuChip<String>(
                label: 'Category',
                value: filters.categoryId,
                defaultValue: '',
                options: categoryOptions,
                onSelected: (value) => onFiltersChanged(filters.copyWith(categoryId: value)),
              ),
              FilterMenuChip<CatalogStatusFilter>(
                label: 'Status',
                value: filters.status,
                defaultValue: CatalogStatusFilter.all,
                options: [
                  for (var status in CatalogStatusFilter.values)
                    FilterOption(status, status.label),
                ],
                onSelected: (value) => onFiltersChanged(filters.copyWith(status: value)),
              ),
              FilterMenuChip<StockFilter>(
                label: 'Stock',
                value: filters.stock,
                defaultValue: StockFilter.all,
                options: const [
                  FilterOption(StockFilter.all, 'All'),
                  FilterOption(StockFilter.low, 'Low (${AdminConfig.lowStockThreshold} or fewer)'),
                  FilterOption(StockFilter.outOfStock, 'Out of stock'),
                  FilterOption(StockFilter.notTracked, 'Not tracked'),
                ],
                onSelected: (value) => onFiltersChanged(filters.copyWith(stock: value)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ResultCountRow(
            text: filters.isActive
              ? '${products.length} of ${AdminFormat.plural(total, 'product')}'
              : AdminFormat.plural(total, 'product'),
            onClear: filters.isActive ? onClearFilters : null,
          ),
          const SizedBox(height: 4),
        ],
        itemCount: products.length,
        empty: Padding(
          padding: const EdgeInsets.only(top: 24),
          child: AdminEmptyView(
            icon: Icons.search_off_rounded,
            title: 'No matching products',
            message: 'Try another search or change the filters.',
            action: OutlinedButton.icon(
              onPressed: onClearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Clear filters'),
            ),
          ),
        ),
        itemBuilder: (context, index) {
          var product = products[index];
          return AdminProductTile(
            product: product,
            categoryTitle: state.productCategoryTitle(product),
            busy: state.busyIds.contains(product.productId),
            onTap: () => onOpen(product),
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
}
