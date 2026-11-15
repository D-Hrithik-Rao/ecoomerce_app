import 'category.dart';

/// `Businesses/{bid}/Settings/home`: the store home's featured categories
/// section, e.g. "Shop by School". The admin sets its title, whether it
/// shows, and the categories it lists in order: top-level categories or
/// subcategories. With none chosen it lists the top-level categories.
class FeaturedCategoriesEntity {
  static const defaultTitle = 'Shop by Category';
  static const maxTitleLength = 60;
  static const maxCategories = 30;

  /// '' shows [defaultTitle].
  final String title;
  final bool visible;
  final List<String> categoryIds;

  const FeaturedCategoriesEntity({this.title = '', this.visible = true, this.categoryIds = const []});

  /// Reads the document tolerantly: anything unexpected falls back to the
  /// default (shown, default title, top-level categories).
  factory FeaturedCategoriesEntity.fromMap(Map<String, dynamic> ? data) {
    var title = data?['featuredTitle'];
    var visible = data?['featuredVisible'];
    var ids = data?['featuredCategoryIds'];
    return FeaturedCategoriesEntity(
      title: title is String ? title.trim() : '',
      visible: visible is bool ? visible : true,
      categoryIds: ids is List
        ? <String>{for (var id in ids) if (id is String && id.trim().isNotEmpty) id.trim()}.toList()
        : const [],
    );
  }

  String get displayTitle => title.trim().isEmpty ? defaultTitle : title.trim();

  /// The categories the section lists, taken from the store's [categories]:
  /// the chosen ones in order (deleted ones are skipped), else the top-level
  /// categories.
  List<CategoryEntity> resolve(List<CategoryEntity> categories) {
    if (categoryIds.isNotEmpty) {
      var byId = {for (var category in categories) category.categoryId: category};
      var chosen = [for (var id in categoryIds) if (byId[id] != null) byId[id]!];
      if (chosen.isNotEmpty) return chosen;
    }
    return CategoryTree.topLevel(categories);
  }

  FeaturedCategoriesEntity copyWith({String ? title, bool ? visible, List<String> ? categoryIds}) =>
    FeaturedCategoriesEntity(
      title: title ?? this.title,
      visible: visible ?? this.visible,
      categoryIds: categoryIds ?? this.categoryIds,
    );

  /// What firestore.rules would refuse, or null.
  String ? get problem {
    if (title.trim().length > maxTitleLength) return 'Use a title of at most $maxTitleLength characters.';
    if (categoryIds.length > maxCategories) return 'Choose at most $maxCategories categories.';
    if (categoryIds.toSet().length != categoryIds.length) return 'A category is chosen twice. Remove one.';
    if (categoryIds.any((id) => id.isEmpty || id.length > 128)) return 'A chosen category is not valid. Remove it.';
    return null;
  }

  Map<String, dynamic> toMap() => {
    'featuredTitle': title.trim(),
    'featuredVisible': visible,
    'featuredCategoryIds': categoryIds,
  };
}
