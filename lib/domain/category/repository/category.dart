import 'package:dartz/dartz.dart';

abstract class CategoryRepository {

  Future<Either> getCategories();

  /// The home's featured categories section (`Settings/home`), as a
  /// `FeaturedCategoriesEntity`.
  Future<Either> getFeaturedCategories();
}
