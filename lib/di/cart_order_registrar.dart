import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/data/order/repository/order.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/domain/order/repository/order.dart';
import 'package:babli_fashion/domain/order/usecases/add_to_cart.dart';
import 'package:babli_fashion/domain/order/usecases/get_cart_products.dart';
import 'package:babli_fashion/domain/order/usecases/get_orders.dart';
import 'package:babli_fashion/domain/order/usecases/order_registration.dart';
import 'package:babli_fashion/domain/order/usecases/remove_cart_product.dart';

import 'core_registrar.dart';

/// Cart, checkout and the customer's orders.
void registerCartOrderDependencies() {
  sl.registerSingleton<OrderFirebaseService>(OrderFirebaseServiceImpl(paths: registeredPaths()));
  sl.registerSingleton<OrderRepository>(OrderRepositoryImpl());

  sl.registerSingleton<AddToCartUseCase>(AddToCartUseCase());
  sl.registerSingleton<GetCartProductsUseCase>(GetCartProductsUseCase());
  sl.registerSingleton<RemoveCartProductUseCase>(RemoveCartProductUseCase());
  sl.registerSingleton<OrderRegistrationUseCase>(OrderRegistrationUseCase());
  sl.registerSingleton<GetOrdersUseCase>(GetOrdersUseCase());
}
