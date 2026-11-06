import 'package:babli_fashion/domain/category/entity/category.dart';

abstract class AdminCategoriesState {}

class AdminCategoriesLoading extends AdminCategoriesState {}

class AdminCategoriesLoaded extends AdminCategoriesState {
  /// Sorted by title.
  final List<CategoryEntity> categories;

  /// Products per category id, archived products included.
  final Map<String, int> productCounts;
  final Map<String, int> archivedCounts;
  final int totalProducts;

  /// Set when the products could not be loaded, so the counts are unknown.
  final String ? countsError;

  /// Categories with an update in progress.
  final Set<String> busyIds;
  final bool refreshing;

  AdminCategoriesLoaded({
    required this.categories,
    required this.productCounts,
    required this.archivedCounts,
    required this.totalProducts,
    this.countsError,
    this.busyIds = const {},
    this.refreshing = false,
  });

  /// Number of products using [categoryId]; null when unknown.
  int? productCount(String categoryId) =>
    countsError != null ? null : productCounts[categoryId] ?? 0;

  int archivedCount(String categoryId) => archivedCounts[categoryId] ?? 0;

  AdminCategoriesLoaded copyWith({
    List<CategoryEntity> ? categories,
    Set<String> ? busyIds,
    bool ? refreshing,
  }) {
    return AdminCategoriesLoaded(
      categories: categories ?? this.categories,
      productCounts: productCounts,
      archivedCounts: archivedCounts,
      totalProducts: totalProducts,
      countsError: countsError,
      busyIds: busyIds ?? this.busyIds,
      refreshing: refreshing ?? this.refreshing,
    );
  }
}

class AdminCategoriesLoadFailure extends AdminCategoriesState {
  final String errorMessage;
  AdminCategoriesLoadFailure({required this.errorMessage});
}
