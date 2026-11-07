import '../entities/business.dart';
import '../entities/records.dart';

/// Input of "Create business".
class NewBusiness {
  final String businessId;
  final BusinessProfile profile;
  final num shippingFee;
  final num ? freeShippingAbove;

  const NewBusiness({
    required this.businessId,
    required this.profile,
    required this.shippingFee,
    this.freeShippingAbove,
  });
}

/// A key just generated: [key] is shown once and never stored.
class GeneratedKey {
  final String key;
  final String keyId;
  final String last4;
  final DateTime expiresAt;

  const GeneratedKey({required this.key, required this.keyId, required this.last4, required this.expiresAt});
}

/// Everything the Super Admin app reads and writes. Every write follows the
/// contracts in MULTI_BUSINESS_SPEC.md §0.1 (stamps, one batch or
/// transaction per action) and logs a `PlatformAuditLog` entry (plus the
/// business's `AuditLog` for business actions; the business copy of a
/// licence-key entry leaves out the key hash, which the business's admins
/// can read there). Shoppers' Users, Orders, Cart and Favorites are never
/// read.
abstract class SuperAdminRepository {
  // ------------------------------------------------------------ Platform

  Stream<List<BusinessRecord>> watchBusinesses();
  Stream<BusinessRecord?> watchBusiness(String businessId);
  Future<List<BusinessRecord>> listBusinesses();

  Stream<PlatformBranding> watchBranding();
  Future<PlatformBranding> getBranding();
  Future<void> saveBranding(PlatformBranding branding);
  Future<PlatformDefaults> getDefaults();

  /// `PlatformSettings/defaults` as it changes (the built-in defaults while
  /// the document does not exist). The reminder days drive the dashboard's
  /// AMC lists.
  Stream<PlatformDefaults> watchDefaults();
  Future<void> saveDefaults(PlatformDefaults defaults);

  Stream<List<AuditEntry>> watchPlatformAudit({int limit = 200});
  Stream<List<AuditEntry>> watchBusinessAudit(String businessId, {int limit = 200});

  // ------------------------------------------------------------ Businesses

  /// Creates the business, its public profile, store settings and the COD
  /// integration (not allowed) in one batch. Fails if the id is taken.
  Future<void> createBusiness(NewBusiness input);

  /// Updates the profile and mirrors `Public/profile` in the same batch.
  Future<void> updateProfile(String businessId, BusinessProfile profile);

  /// Locks ([mode] `admin` or `all`, [reason] required) or unlocks; writes
  /// the business and `Public/profile` in one batch.
  Future<void> setLock(String businessId, {required bool locked, String mode = '', String reason = ''});

  Stream<StoreSettingsRecord?> watchStoreSettings(String businessId);
  Future<void> saveStoreSettings(String businessId, StoreSettingsRecord settings);

  // ------------------------------------------------------------ Admins & keys

  Stream<List<AdminKeyRecord>> watchKeys(String businessId);
  Future<GeneratedKey> generateKey(String businessId, {String label = '', String boundEmail = ''});
  Future<void> revokeKey(String businessId, String keyId);

  Stream<List<BusinessAdminRecord>> watchAdmins(String businessId);
  Future<void> removeAdmin(String businessId, String uid);

  // ------------------------------------------------------------ AMC

  Stream<List<AmcPeriod>> watchPeriods(String businessId);
  Stream<List<AmcPayment>> watchPayments(String businessId);

  /// Creates a period and refreshes the business's `amc` summary in one
  /// transaction. Refuses invalid dates and periods longer than
  /// `AmcLogic.maxPeriodYears`. Returns the period id.
  Future<String> createPeriod(String businessId, {
    required String startDate,
    required String endDate,
    required num amount,
    String notes = '',
  });

  /// Corrects a period's dates, amount and notes and refreshes the `amc`
  /// summary in one transaction, with an audit entry. The paid amount and
  /// the payments stay as recorded (payments are immutable receipts); the
  /// payment status is recomputed from the new amount.
  Future<void> updatePeriod(String businessId, String periodId, {
    required String startDate,
    required String endDate,
    required num amount,
    String notes = '',
  });

  /// Sets or clears the Razorpay payment link URL of a period.
  Future<void> setPaymentLink(String businessId, String periodId, String url);

  /// Records a payment in one transaction with the receipt counter; updates
  /// the period and the `amc` summary. Returns the receipt number.
  Future<String> recordPayment(String businessId, {
    required String periodId,
    required num amount,
    required String mode,
    String reference = '',
    required DateTime receivedAt,
  });

  // ------------------------------------------------------------ Integrations

  Stream<List<CatalogEntry>> watchCatalog();
  Stream<List<IntegrationRecord>> watchIntegrations(String businessId);
  Future<void> setIntegrationAccess(String businessId, String providerId, {
    required bool allowed,
    required String keysManagedBy,
  });

  /// Writes the v1 provider catalog (only needed when `IntegrationCatalog`
  /// is empty, e.g. before `tool/admin seed` ran).
  Future<void> seedCatalog();
}
