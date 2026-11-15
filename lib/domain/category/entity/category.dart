class CategoryEntity {

  final String title;
  final String categoryId;
  final String image;

  /// Id of the category this one is a subcategory of; '' for a top-level
  /// category. Only one level: a parent is always a top-level category.
  final String parentId;

  CategoryEntity({
    required this.title,
    required this.categoryId,
    required this.image,
    this.parentId = '',
  });

  bool get isSubcategory => parentId.trim().isNotEmpty;

}

/// Category and subcategory lookups over a list of categories.
class CategoryTree {

  /// Categories shown at the top level: those without a parent, and those
  /// whose parent no longer exists (so nothing disappears from the store).
  static List<CategoryEntity> topLevel(List<CategoryEntity> categories) {
    var ids = {for (var category in categories) category.categoryId};
    return [
      for (var category in categories)
        if (!category.isSubcategory || !ids.contains(category.parentId.trim())) category,
    ];
  }

  /// Subcategories of [categoryId], in list order.
  static List<CategoryEntity> childrenOf(String categoryId, List<CategoryEntity> categories) {
    var id = categoryId.trim();
    if (id.isEmpty) return const [];
    return [for (var category in categories) if (category.parentId.trim() == id) category];
  }

  static CategoryEntity ? find(String categoryId, List<CategoryEntity> categories) {
    var id = categoryId.trim();
    if (id.isEmpty) return null;
    for (var category in categories) {
      if (category.categoryId == id) return category;
    }
    return null;
  }
}
