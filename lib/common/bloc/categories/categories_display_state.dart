import 'package:babli_fashion/domain/category/entity/category.dart';

abstract class CategoriesDisplayState {}

class CategoriesLoading extends CategoriesDisplayState {}

class CategoriesLoaded extends CategoriesDisplayState {
  /// What the store lists: the top-level categories (subcategories show
  /// inside their category's page).
  final List<CategoryEntity> categories;

  /// Every category, subcategories included.
  final List<CategoryEntity> all;

  CategoriesLoaded({required List<CategoryEntity> categories})
    : all = categories,
      categories = CategoryTree.topLevel(categories);

  /// Subcategories of [categoryId].
  List<CategoryEntity> childrenOf(String categoryId) => CategoryTree.childrenOf(categoryId, all);
}

class LoadCategoriesFailure extends CategoriesDisplayState {}
