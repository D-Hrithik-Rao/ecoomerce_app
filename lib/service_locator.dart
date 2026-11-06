

import 'package:babli_fashion/data/auth/repository/auth_repository_impl.dart';
import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/data/banner/repository/banner_repository_impl.dart';
import 'package:babli_fashion/data/category/repository/category.dart';
import 'package:babli_fashion/data/category/source/category_firebase_service.dart';
import 'package:babli_fashion/data/order/repository/order.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/data/product/repository/product.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/admin_service_locator.dart';
import 'package:babli_fashion/domain/auth/usecases/get_account_status.dart';
import 'package:babli_fashion/domain/auth/usecases/get_ages.dart';
import 'package:babli_fashion/domain/auth/usecases/get_current_user_id.dart';
import 'package:babli_fashion/domain/auth/usecases/get_user.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/domain/auth/usecases/is_logged_in.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/send_password_reset_email.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/domain/auth/usecases/signin.dart';
import 'package:babli_fashion/domain/auth/usecases/signin_with_role.dart';
import 'package:babli_fashion/domain/auth/usecases/siginup.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';
import 'package:babli_fashion/domain/banner/usecases/get_banners.dart';
import 'package:babli_fashion/domain/category/usecases/get_categories.dart';
import 'package:babli_fashion/domain/order/repository/order.dart';
import 'package:babli_fashion/domain/order/usecases/add_to_cart.dart';
import 'package:babli_fashion/domain/order/usecases/get_cart_products.dart';
import 'package:babli_fashion/domain/order/usecases/get_orders.dart';
import 'package:babli_fashion/domain/order/usecases/order_registration.dart';
import 'package:babli_fashion/domain/order/usecases/remove_cart_product.dart';
import 'package:babli_fashion/domain/product/repository/product.dart';
import 'package:babli_fashion/domain/product/usecases/add_or_remove_favorite_product.dart';
import 'package:babli_fashion/domain/product/usecases/get_favorties_products.dart';
import 'package:babli_fashion/domain/product/usecases/get_new_in.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_category_id.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_title.dart';
import 'package:babli_fashion/domain/product/usecases/get_top_selling.dart';
import 'package:babli_fashion/domain/product/usecases/is_favorite.dart';
import 'package:get_it/get_it.dart';

import 'data/product/source/product_firebase_service.dart';
import 'domain/category/repository/category.dart';

final sl = GetIt.instance;

Future<void> initializeDependencies() async {

  // Services
  
  sl.registerSingleton<AuthFirebaseService>(
    AuthFirebaseServiceImpl()
  );

  sl.registerSingleton<CategoryFirebaseService>(
    CategoryFirebaseServiceImpl()
  );

   sl.registerSingleton<ProductFirebaseService>(
    ProductFirebaseServiceImpl()
  );

  sl.registerSingleton<OrderFirebaseService>(
    OrderFirebaseServiceImpl()
  );


  // Repositories

  sl.registerSingleton<AuthRepository>(
    AuthRepositoryImpl()
  );

  sl.registerSingleton<CategoryRepository>(
    CategoryRepositoryImpl()
  );

  sl.registerSingleton<ProductRepository>(
    ProductRepositoryImpl()
  );

  sl.registerSingleton<OrderRepository>(
    OrderRepositoryImpl()
  );


  // Usecases

  sl.registerSingleton<SignupUseCase>(
    SignupUseCase()
  );

  sl.registerSingleton<GetAgesUseCase>(
    GetAgesUseCase()
  );

  sl.registerSingleton<SigninUseCase>(
    SigninUseCase()
  );

  sl.registerSingleton<SendPasswordResetEmailUseCase>(
    SendPasswordResetEmailUseCase()
  );

  sl.registerSingleton<IsLoggedInUseCase>(
    IsLoggedInUseCase()
  );

  sl.registerSingleton<GetUserUseCase>(
    GetUserUseCase()
  );

  sl.registerSingleton<GetCategoriesUseCase>(
    GetCategoriesUseCase()
  );

  // Home screen banners (lazy: nothing touches Firebase until first use).
  sl.registerLazySingleton<BannerRepository>(() => BannerRepositoryImpl());
  sl.registerSingleton<GetBannersUseCase>(GetBannersUseCase());

  sl.registerSingleton<GetTopSellingUseCase>(
    GetTopSellingUseCase()
  );

  sl.registerSingleton<GetNewInUseCase>(
    GetNewInUseCase()
  );

  sl.registerSingleton<GetProductsByCategoryIdUseCase>(
    GetProductsByCategoryIdUseCase()
  );

  sl.registerSingleton<GetProductsByTitleUseCase>(
    GetProductsByTitleUseCase()
  );

  sl.registerSingleton<AddToCartUseCase>(
    AddToCartUseCase()
  );

  sl.registerSingleton<GetCartProductsUseCase>(
    GetCartProductsUseCase()
  );

  sl.registerSingleton<RemoveCartProductUseCase>(
    RemoveCartProductUseCase()
  );

  sl.registerSingleton<OrderRegistrationUseCase>(
    OrderRegistrationUseCase()
  );

  sl.registerSingleton<AddOrRemoveFavoriteProductUseCase>(
    AddOrRemoveFavoriteProductUseCase()
  );

  sl.registerSingleton<IsFavoriteUseCase>(
    IsFavoriteUseCase()
  );

   sl.registerSingleton<GetFavortiesProductsUseCase>(
    GetFavortiesProductsUseCase()
  );

  sl.registerSingleton<GetOrdersUseCase>(
    GetOrdersUseCase()
  );

  sl.registerSingleton<IsAdminUseCase>(
    IsAdminUseCase()
  );

  sl.registerSingleton<GetAccountStatusUseCase>(
    GetAccountStatusUseCase()
  );

  sl.registerSingleton<SignOutUseCase>(
    SignOutUseCase()
  );

  sl.registerSingleton<ResolveSessionRoleUseCase>(
    ResolveSessionRoleUseCase()
  );

  sl.registerSingleton<SigninWithRoleUseCase>(
    SigninWithRoleUseCase()
  );

  sl.registerSingleton<GetCurrentUserIdUseCase>(
    GetCurrentUserIdUseCase()
  );


  // Admin dashboard

  registerAdminDependencies();
}
