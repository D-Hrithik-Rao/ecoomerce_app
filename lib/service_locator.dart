import 'package:babli_fashion/admin_service_locator.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/di/auth_registrar.dart';
import 'package:babli_fashion/di/business_registrar.dart';
import 'package:babli_fashion/di/cart_order_registrar.dart';
import 'package:babli_fashion/di/catalog_registrar.dart';
import 'package:babli_fashion/di/core_registrar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_host.dart';
import 'package:babli_fashion/presentation/session/store_admin_host.dart';

export 'package:babli_fashion/core/di/locator.dart' show sl;

/// Registers everything the store app uses. main.dart and the tests call
/// this; each feature has its own registrar.
Future<void> initializeDependencies() async {
  registerCoreDependencies();
  registerAuthDependencies();
  registerCatalogDependencies();
  registerCartOrderDependencies();
  registerBusinessDependencies();

  // Admin dashboard
  registerAdminDependencies();
  // How the admin widget kit leaves the dashboard into this store app.
  sl.registerSingleton<AdminHost>(storeAdminHost());
}
