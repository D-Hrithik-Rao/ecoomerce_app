import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/data/auth/repository/admin_key_repository_impl.dart';
import 'package:babli_fashion/data/auth/source/admin_key_firebase_service.dart';
import 'package:babli_fashion/data/business/repository/admin_settings_repository_impl.dart';
import 'package:babli_fashion/data/business/repository/branding_repository_impl.dart';
import 'package:babli_fashion/data/business/repository/checkout_repository_impl.dart';
import 'package:babli_fashion/data/business/source/branding_cache.dart';
import 'package:babli_fashion/domain/auth/repository/admin_key_repository.dart';
import 'package:babli_fashion/domain/auth/usecases/activate_admin_key.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';

import 'core_registrar.dart';

/// The business around the store: branding and lock state, the checkout
/// quote, admin-key activation and the admin Settings. All lazy, so nothing
/// touches Firebase until first use.
void registerBusinessDependencies() {
  sl.registerLazySingleton<BrandingRepository>(() => BrandingRepositoryImpl(
    paths: registeredPaths(),
    cache: SharedPreferencesBrandingCache((registeredPaths() ?? const FirestorePaths.fromEnvironment()).businessId),
  ));
  sl.registerLazySingleton<CheckoutRepository>(() => CheckoutRepositoryImpl(paths: registeredPaths()));
  sl.registerLazySingleton<AdminSettingsRepository>(() => AdminSettingsRepositoryImpl(paths: registeredPaths()));

  sl.registerLazySingleton<AdminKeyFirebaseService>(() => AdminKeyFirebaseServiceImpl(paths: registeredPaths()));
  sl.registerLazySingleton<AdminKeyRepository>(() => AdminKeyRepositoryImpl());
  sl.registerSingleton<ActivateAdminKeyUseCase>(ActivateAdminKeyUseCase());
}
