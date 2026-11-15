import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/data/banner/repository/banner_repository_impl.dart';
import 'package:babli_fashion/data/category/repository/category.dart';
import 'package:babli_fashion/data/category/source/category_firebase_service.dart';
import 'package:babli_fashion/data/product/repository/product.dart';
import 'package:babli_fashion/data/product/source/product_firebase_service.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';
import 'package:babli_fashion/domain/banner/usecases/get_banners.dart';
import 'package:babli_fashion/domain/category/repository/category.dart';
import 'package:babli_fashion/domain/category/usecases/get_categories.dart';
import 'package:babli_fashion/domain/product/repository/product.dart';
import 'package:babli_fashion/domain/product/usecases/add_or_remove_favorite_product.dart';
import 'package:babli_fashion/domain/product/usecases/get_favorties_products.dart';
import 'package:babli_fashion/domain/product/usecases/get_new_in.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_category_id.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_title.dart';
import 'package:babli_fashion/domain/product/usecases/get_top_selling.dart';
import 'package:babli_fashion/domain/product/usecases/is_favorite.dart';

import 'core_registrar.dart';

/// The store catalog: categories, products, favorites and home banners.
void registerCatalogDependencies() {
  sl.registerSingleton<CategoryFirebaseService>(CategoryFirebaseServiceImpl(paths: registeredPaths()));
  sl.registerSingleton<ProductFirebaseService>(ProductFirebaseServiceImpl(paths: registeredPaths()));

  sl.registerSingleton<CategoryRepository>(CategoryRepositoryImpl());
  sl.registerSingleton<ProductRepository>(ProductRepositoryImpl());
  // Lazy: nothing touches Firebase until the banners are first shown.
  sl.registerLazySingleton<BannerRepository>(() => BannerRepositoryImpl(paths: registeredPaths()));

  sl.registerSingleton<GetCategoriesUseCase>(GetCategoriesUseCase());
  sl.registerSingleton<GetFeaturedCategoriesUseCase>(GetFeaturedCategoriesUseCase());
  sl.registerSingleton<GetBannersUseCase>(GetBannersUseCase());
  sl.registerSingleton<GetTopSellingUseCase>(GetTopSellingUseCase());
  sl.registerSingleton<GetNewInUseCase>(GetNewInUseCase());
  sl.registerSingleton<GetProductsByCategoryIdUseCase>(GetProductsByCategoryIdUseCase());
  sl.registerSingleton<GetProductsByTitleUseCase>(GetProductsByTitleUseCase());
  sl.registerSingleton<AddOrRemoveFavoriteProductUseCase>(AddOrRemoveFavoriteProductUseCase());
  sl.registerSingleton<IsFavoriteUseCase>(IsFavoriteUseCase());
  sl.registerSingleton<GetFavortiesProductsUseCase>(GetFavortiesProductsUseCase());
}
