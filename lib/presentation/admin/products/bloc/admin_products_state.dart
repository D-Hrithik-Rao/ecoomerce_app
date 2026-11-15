import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

abstract class AdminProductsState {}

class AdminProductsLoading extends AdminProductsState {}

class AdminProductsLoaded extends AdminProductsState {
  /// Every product, archived ones included, newest first.
  final List<ProductEntity> products;

  /// Sorted by title.
  final List<CategoryEntity> categories;

  /// Set when the categories could not be loaded; products still show, with
  /// category ids instead of names.
  final String ? categoriesError;

  /// Products with an update in progress.
  final Set<String> busyIds;
  final bool refreshing;

  AdminProductsLoaded({
    required this.products,
    required this.categories,
    this.categoriesError,
    this.busyIds = const {},
    this.refreshing = false,
  });

  late final Map<String, String> _categoryTitles = {
    for (var category in categories) category.categoryId: category.title,
  };

  /// "Uniform › Somaiya" for a product with a subcategory, else the
  /// category's title.
  String productCategoryTitle(ProductEntity product) {
    var category = categoryTitle(product.categoryId);
    var subcategoryId = product.subcategoryId.trim();
    if (subcategoryId.isEmpty) return category;
    var subcategory = _categoryTitles[subcategoryId];
    return subcategory == null ? category : '$category › $subcategory';
  }

  String categoryTitle(String categoryId) {
    if (categoryId.trim().isEmpty) return 'No category';
    var title = _categoryTitles[categoryId];
    if (title != null) return title;
    return categoriesError != null ? categoryId : 'Unknown category ($categoryId)';
  }

  AdminProductsLoaded copyWith({
    List<ProductEntity> ? products,
    Set<String> ? busyIds,
    bool ? refreshing,
  }) {
    return AdminProductsLoaded(
      products: products ?? this.products,
      categories: categories,
      categoriesError: categoriesError,
      busyIds: busyIds ?? this.busyIds,
      refreshing: refreshing ?? this.refreshing,
    );
  }
}

class AdminProductsLoadFailure extends AdminProductsState {
  final String errorMessage;
  AdminProductsLoadFailure({required this.errorMessage});
}
