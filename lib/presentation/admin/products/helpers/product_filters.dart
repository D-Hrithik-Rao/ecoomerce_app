import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

/// Stock situation of a product, derived from its tracked `stock`.
enum StockLevel {
  notTracked,
  outOfStock,
  low,
  inStock
}

StockLevel stockLevelFor(int ? stock) {
  if (stock == null) return StockLevel.notTracked;
  if (stock <= 0) return StockLevel.outOfStock;
  if (stock <= AdminConfig.lowStockThreshold) return StockLevel.low;
  return StockLevel.inStock;
}

/// Tracked stock at or below the low-stock threshold, out of stock included
/// (the same definition the overview uses for its low-stock count).
bool isLowStock(ProductEntity product) =>
  product.stock != null && product.stock! <= AdminConfig.lowStockThreshold;

bool isOutOfStock(ProductEntity product) =>
  product.stock != null && product.stock! <= 0;

enum CatalogStatusFilter {
  all('All'),
  active('Active'),
  archived('Archived');

  final String label;
  const CatalogStatusFilter(this.label);
}

enum StockFilter {
  all('All'),
  low('Low stock'),
  outOfStock('Out of stock'),
  notTracked('Not tracked');

  final String label;
  const StockFilter(this.label);
}

/// Catalog tab filters. An empty [categoryId] means every category.
class CatalogFilters {
  final String query;
  final String categoryId;
  final CatalogStatusFilter status;
  final StockFilter stock;

  const CatalogFilters({
    this.query = '',
    this.categoryId = '',
    this.status = CatalogStatusFilter.all,
    this.stock = StockFilter.all,
  });

  bool get isActive =>
    query.trim().isNotEmpty ||
    categoryId.isNotEmpty ||
    status != CatalogStatusFilter.all ||
    stock != StockFilter.all;

  CatalogFilters copyWith({
    String ? query,
    String ? categoryId,
    CatalogStatusFilter ? status,
    StockFilter ? stock,
  }) {
    return CatalogFilters(
      query: query ?? this.query,
      categoryId: categoryId ?? this.categoryId,
      status: status ?? this.status,
      stock: stock ?? this.stock,
    );
  }
}

/// Inventory tab filters. Archived products are hidden unless
/// [includeArchived] is set, so the low/out-of-stock counts match the
/// overview (which counts active products only).
class InventoryFilters {
  final String query;
  final StockFilter stock;
  final bool includeArchived;

  const InventoryFilters({
    this.query = '',
    this.stock = StockFilter.all,
    this.includeArchived = false,
  });

  bool get isActive => query.trim().isNotEmpty || stock != StockFilter.all || includeArchived;

  InventoryFilters copyWith({
    String ? query,
    StockFilter ? stock,
    bool ? includeArchived,
  }) {
    return InventoryFilters(
      query: query ?? this.query,
      stock: stock ?? this.stock,
      includeArchived: includeArchived ?? this.includeArchived,
    );
  }
}

/// Case-insensitive title search; an exact product id also matches, and so
/// does part of the SKU, ignoring case and spaces ("bf 00" finds BF001).
bool matchesQuery(ProductEntity product, String query) {
  var q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (product.title.toLowerCase().contains(q) || product.productId.toLowerCase() == q) return true;
  var sku = ProductDraftValidator.normalizeSku(query);
  return sku.isNotEmpty && ProductDraftValidator.normalizeSku(product.sku).contains(sku);
}

bool matchesStock(ProductEntity product, StockFilter filter) {
  switch (filter) {
    case StockFilter.all:
      return true;
    case StockFilter.low:
      return isLowStock(product);
    case StockFilter.outOfStock:
      return isOutOfStock(product);
    case StockFilter.notTracked:
      return product.stock == null;
  }
}

bool matchesStatus(ProductEntity product, CatalogStatusFilter filter) {
  switch (filter) {
    case CatalogStatusFilter.all:
      return true;
    case CatalogStatusFilter.active:
      return !product.archived;
    case CatalogStatusFilter.archived:
      return product.archived;
  }
}

/// Products matching every catalog filter, in the repository order (newest first).
List<ProductEntity> filterCatalog(List<ProductEntity> products, CatalogFilters filters) {
  return products.where((product) =>
    matchesQuery(product, filters.query) &&
    (filters.categoryId.isEmpty || product.categoryId == filters.categoryId ||
      product.subcategoryId == filters.categoryId) &&
    matchesStatus(product, filters.status) &&
    matchesStock(product, filters.stock)
  ).toList();
}

/// Products in scope for the inventory tab before the stock filter is applied
/// (search and archived visibility), used for the filter chip counts.
List<ProductEntity> inventoryScope(List<ProductEntity> products, InventoryFilters filters) {
  return products.where((product) =>
    (filters.includeArchived || !product.archived) &&
    matchesQuery(product, filters.query)
  ).toList();
}

/// Lowest stock first, untracked products last, then by title.
List<ProductEntity> sortByStock(Iterable<ProductEntity> products) {
  var sorted = products.toList();
  int byTitle(ProductEntity a, ProductEntity b) =>
    a.title.toLowerCase().compareTo(b.title.toLowerCase());
  sorted.sort((a, b) {
    var stockA = a.stock;
    var stockB = b.stock;
    if (stockA == null && stockB == null) return byTitle(a, b);
    if (stockA == null) return 1;
    if (stockB == null) return -1;
    var byStock = stockA.compareTo(stockB);
    return byStock != 0 ? byStock : byTitle(a, b);
  });
  return sorted;
}

/// "Men", "Women", "Unisex", "Boys", "Girls" or "Kids" ([ProductGender]).
String genderLabel(int gender) => ProductGender.label(gender);

/// Whether the store shows the discounted price (with the original price
/// struck through). Mirrors the customer product card.
bool hasDiscount(ProductEntity product) => product.discountedPrice > 0;
