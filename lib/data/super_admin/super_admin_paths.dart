/// Firestore paths used by the Super Admin app (MULTI_BUSINESS_SPEC.md §3).
///
/// The store app's `FirestorePaths` is bound to one business (`BUSINESS_ID`);
/// the Super Admin works across every business, so it takes the business id
/// per call. The names match `FirestorePaths` and `firestore.rules`.
class SuperAdminPaths {
  SuperAdminPaths._();

  // Platform level.
  static const businesses = 'Businesses';
  static const platformAdmins = 'PlatformAdmins';
  static const platformBranding = 'PlatformSettings/branding';
  static const platformDefaults = 'PlatformSettings/defaults';
  static const integrationCatalog = 'IntegrationCatalog';
  static const platformAuditLog = 'PlatformAuditLog';

  static String platformAdmin(String uid) => '$platformAdmins/$uid';
  static String catalogEntry(String providerId) => '$integrationCatalog/$providerId';
  static String receiptCounter(String financialYear) => 'PlatformCounters/receipt_$financialYear';

  /// Tenant -> business mapping `{businessId}` (create-once).
  static String tenant(String tenantId) => 'Tenants/$tenantId';

  // One business.
  static String business(String bid) => '$businesses/$bid';
  static String publicProfile(String bid) => '${business(bid)}/Public/profile';
  static String storeSettings(String bid) => '${business(bid)}/Settings/store';

  /// Only role removal is ever written here; never read.
  static String businessUser(String bid, String uid) => '${business(bid)}/Users/$uid';

  static String admins(String bid) => '${business(bid)}/Admins';
  static String admin(String bid, String uid) => '${admins(bid)}/$uid';
  static String adminKeys(String bid) => '${business(bid)}/AdminKeys';
  static String adminKey(String bid, String keyId) => '${adminKeys(bid)}/$keyId';
  static String amcPeriods(String bid) => '${business(bid)}/AmcPeriods';
  static String amcPeriod(String bid, String periodId) => '${amcPeriods(bid)}/$periodId';
  static String amcPayments(String bid) => '${business(bid)}/AmcPayments';
  static String integrations(String bid) => '${business(bid)}/Integrations';
  static String integration(String bid, String providerId) => '${integrations(bid)}/$providerId';
  static String auditLog(String bid) => '${business(bid)}/AuditLog';
}
