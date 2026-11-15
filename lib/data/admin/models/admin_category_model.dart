import 'package:babli_fashion/domain/category/entity/category.dart';

/// Tolerant reader of `Categories/{categoryId}` documents. The document id
/// is the category id (the seed data and admin writes keep the `categoryId`
/// field equal to it).
class AdminCategoryModel {
  final String categoryId;
  final String title;
  final String image;
  final String parentId;

  const AdminCategoryModel({
    required this.categoryId,
    required this.title,
    required this.image,
    this.parentId = '',
  });

  factory AdminCategoryModel.fromMap(String categoryId, Map<String, dynamic> map) {
    return AdminCategoryModel(
      categoryId: categoryId,
      title: _text(map['title']),
      image: _text(map['image']),
      parentId: _text(map['parentId']).trim(),
    );
  }

  /// Orders categories by title (case-insensitive), then id.
  static int compareByTitle(CategoryEntity a, CategoryEntity b) {
    var byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return byTitle != 0 ? byTitle : a.categoryId.compareTo(b.categoryId);
  }

  static String _text(Object ? value) {
    if (value == null) return '';
    return value is String ? value : value.toString();
  }
}

extension AdminCategoryXModel on AdminCategoryModel {
  CategoryEntity toEntity() {
    return CategoryEntity(
      categoryId: categoryId,
      title: title,
      image: image,
      parentId: parentId,
    );
  }
}
