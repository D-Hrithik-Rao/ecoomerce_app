import 'package:babli_fashion/core/configs/app_flags.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/core/tenant/auth_tenant_configurator.dart';
import 'package:babli_fashion/core/tenant/business_context.dart';

/// Build-time configuration shared by every feature: the business this app
/// is built for, feature flags, Firestore paths and the auth tenant setup.
/// Nothing here touches Firebase when it is registered.
void registerCoreDependencies() {
  const context = BusinessContext.fromEnvironment();
  sl.registerSingleton<BusinessContext>(context);
  sl.registerSingleton<AppFlags>(const AppFlags.fromEnvironment());
  sl.registerSingleton<FirestorePaths>(const FirestorePaths(context));
  sl.registerLazySingleton<AuthTenantConfigurator>(() => FirebaseAuthTenantConfigurator(sl<BusinessContext>()));
}

/// The registered [FirestorePaths], or null when the core registration has
/// not run (a feature registrar used on its own, e.g. in a test); the data
/// sources then default to the same paths from the build defines.
FirestorePaths ? registeredPaths() => sl.isRegistered<FirestorePaths>() ? sl<FirestorePaths>() : null;

/// The registered [AppFlags], or the build defines when the core
/// registration has not run.
AppFlags registeredFlags() => sl.isRegistered<AppFlags>() ? sl<AppFlags>() : const AppFlags.fromEnvironment();
