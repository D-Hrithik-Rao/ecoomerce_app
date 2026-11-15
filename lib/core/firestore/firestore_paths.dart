import '../tenant/business_context.dart';

/// Every Firestore path the apps use, plus the image folders, in one place.
///
/// The store data (catalog, users with their cart and favorites, orders,
/// audits) lives under the business document `Businesses/{bid}`
/// (MULTI_BUSINESS_SPEC.md §3.2). Only `Ages` stays global. The legacy root
/// collections are read-only until the Babli migration is verified; the app
/// no longer uses them.
///
/// All values are slash-separated paths for `FirebaseFirestore.collection`
/// and `FirebaseFirestore.doc`. Ids must already be valid document ids.
class FirestorePaths {
  // Collection ids shared by the legacy and business-scoped layouts.
  static const usersId = 'Users';
  static const cartId = 'Cart';
  static const favoritesId = 'Favorites';
  static const ordersId = 'Orders';
  static const productsId = 'Products';
  static const categoriesId = 'Categories';
  static const bannersId = 'Banners';
  static const agesId = 'Ages';
  static const orderAuditsId = 'OrderAudits';
  static const businessesId = 'Businesses';

  /// Storage image folders of the legacy root layout (kept for reference and
  /// for recognising old image URLs; new uploads use the business folders).
  static const legacyProductImagesFolder = '$productsId/Images';
  static const legacyCategoryImagePrefix = '$categoriesId/Images/';
  static const legacyBannerImagePrefix = '$bannersId/Images/';

  /// Cloudinary folder prefix of the legacy layout.
  static const legacyCloudinaryRoot = 'babli';

  final BusinessContext context;

  const FirestorePaths(this.context);

  /// Paths for the business this build is for (`BUSINESS_ID`).
  const FirestorePaths.fromEnvironment() : context = const BusinessContext.fromEnvironment();

  String get businessId => context.businessId;

  // ------------------------------------------------------ Business document

  String get businesses => businessesId;
  String get businessDoc => '$businesses/$businessId';

  /// Public mirror of the business (name, logo, lock state), readable
  /// before sign-in.
  String get publicProfile => '$businessDoc/Public/profile';

  /// Store settings: `shippingFee`, `freeShippingAbove`, contact details.
  String get storeSettings => '$businessDoc/Settings/store';

  /// The store home's featured categories section (public).
  String get homeSettings => '$businessDoc/Settings/home';

  /// The bulk upload's saved column matching (admins only).
  String get importMapping => '$businessDoc/Settings/importMapping';

  // ----------------------------------------------- Store data (per business)

  String get products => '$businessDoc/$productsId';
  String product(String productId) => '$products/$productId';

  String get categories => '$businessDoc/$categoriesId';
  String category(String categoryId) => '$categories/$categoryId';

  String get banners => '$businessDoc/$bannersId';
  String banner(String bannerId) => '$banners/$bannerId';

  /// Global age options (the only store data that stays at the root).
  String get ages => agesId;

  String get users => '$businessDoc/$usersId';
  String user(String uid) => '$users/$uid';

  String cart(String uid) => '${user(uid)}/$cartId';
  String cartItem(String uid, String itemId) => '${cart(uid)}/$itemId';

  String favorites(String uid) => '${user(uid)}/$favoritesId';

  /// Every order of the business. Shoppers query it with
  /// `where('userId', '==', uid)`; admins list it directly. Collection-group
  /// queries are denied by the rules.
  String get orders => '$businessDoc/$ordersId';
  String order(String orderId) => '$orders/$orderId';

  /// Price checks (written by Cloud Functions on Blaze only).
  String get orderAudits => '$businessDoc/$orderAuditsId';
  String orderAudit(String orderId) => '$orderAudits/$orderId';

  /// Append-only audit entries of admin and Super Admin actions.
  String get auditLog => '$businessDoc/AuditLog';

  // ---------------------------------------------- Images (Storage, Cloudinary)

  /// Storage folder of one product's images, e.g.
  /// `Businesses/babli/Products/Images/p1/`.
  String productImagesFolder(String productId) => '$businessDoc/$legacyProductImagesFolder/$productId/';

  /// Storage folder of category images (ends with '/').
  String get categoryImagesFolder => '$businessDoc/$legacyCategoryImagePrefix';

  /// Storage folder of banner images (ends with '/').
  String get bannerImagesFolder => '$businessDoc/$legacyBannerImagePrefix';

  /// Prefix of every Cloudinary folder: `businesses/{bid}` (spec §3.3).
  String get cloudinaryRoot => 'businesses/$businessId';

  /// Cloudinary folder for a Storage-style [folder]:
  /// `Businesses/babli/Products/Images/p1/` -> `businesses/babli/Products/Images/p1`.
  /// A folder without the business prefix is placed under it the same way.
  String cloudinaryFolder(String folder) {
    var relative = folder.startsWith('$businessDoc/') ? folder.substring(businessDoc.length + 1) : folder;
    return '$cloudinaryRoot/${relative.replaceAll(RegExp(r'/+$'), '')}';
  }

  // ----------------------------------------- Business administration (§3.2)

  String get admins => '$businessDoc/Admins';
  String admin(String uid) => '$admins/$uid';

  /// Licence keys; in Spark mode the document id is the key's sha256 hex.
  String get adminKeys => '$businessDoc/AdminKeys';
  String adminKey(String keyId) => '$adminKeys/$keyId';

  String get amcPeriods => '$businessDoc/AmcPeriods';
  String amcPeriod(String periodId) => '$amcPeriods/$periodId';
  String get amcPayments => '$businessDoc/AmcPayments';
  String amcPayment(String paymentId) => '$amcPayments/$paymentId';
  String get amcPaymentLinks => '$businessDoc/AmcPaymentLinks';

  String get integrations => '$businessDoc/Integrations';
  String integration(String providerId) => '$integrations/$providerId';

  String get businessStats => '$businessDoc/Stats/summary';

  // ----------------------------------------------------- Platform (spec §3.1)

  String get platformAdmins => 'PlatformAdmins';
  String platformAdmin(String uid) => '$platformAdmins/$uid';
  String get platformBranding => 'PlatformSettings/branding';
  String get platformDefaults => 'PlatformSettings/defaults';
  String get integrationCatalog => 'IntegrationCatalog';
  String integrationCatalogEntry(String providerId) => '$integrationCatalog/$providerId';
  String tenant(String tenantKey) => 'Tenants/$tenantKey';
  String get platformAuditLog => 'PlatformAuditLog';
  String platformReceiptCounter(String financialYear) => 'PlatformCounters/receipt_$financialYear';
}
