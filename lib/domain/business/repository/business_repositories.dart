import 'package:dartz/dartz.dart';

import '../../order/entities/checkout_quote.dart';
import '../entities/amc.dart';
import '../entities/branding.dart';
import '../entities/integration.dart';
import '../entities/store_settings.dart';
import '../../category/entity/featured_categories.dart';

/// Platform and business branding, and the store's lock state. Never fails:
/// unreadable documents give the defaults.
abstract class BrandingRepository {
  /// Fresh branding. A document that can't be read uses the copy last read
  /// on this device, if any, then the defaults.
  Future<BrandingEntity> getBranding();

  /// The branding last read on this device, or null: shown at start until
  /// [getBranding] answers.
  Future<BrandingEntity ?> getCachedBranding() async => null;

  /// True when `Public/profile` says the store is locked for everyone
  /// (`status == 'locked'`, `lockMode == 'all'`). Readable before sign-in;
  /// false when it can't be read.
  Future<bool> isStoreClosedForEveryone();

  /// `Businesses/{bid}.lockReason` (readable by admins only), or null.
  Future<String ?> getLockReason();
}

/// What checkout charges and whether cash on delivery is available.
abstract class CheckoutRepository {
  Future<CheckoutQuote> getQuote(double subtotal);
}

/// Admin Settings: store settings, payment providers and the AMC.
abstract class AdminSettingsRepository {
  Future<Either<String, StoreSettingsEntity>> getStoreSettings();
  Future<Either<String, StoreSettingsEntity>> saveStoreSettings(StoreSettingsEntity settings);

  /// The providers the Super Admin allowed for this business.
  Future<Either<String, List<IntegrationEntity>>> getIntegrations();

  /// Writes `enabled`, `settings`, `status`, `updatedAt` and `updatedBy`.
  Future<Either<String, IntegrationEntity>> saveIntegration(IntegrationEntity integration);

  Future<Either<String, AmcOverview>> getAmc();

  /// The home's featured categories section (`Settings/home`).
  Future<Either<String, FeaturedCategoriesEntity>> getFeaturedCategories();

  /// Writes `Settings/home` (no audit entry).
  Future<Either<String, FeaturedCategoriesEntity>> saveFeaturedCategories(FeaturedCategoriesEntity settings);
}
