import '../tenant/business_context.dart';

/// Every Firestore path the apps use, plus the image folders, in one place.
///
/// **Stage 1:** the store-data getters return today's legacy root paths
/// (`Products`, `Users/{uid}/Cart`, ...), so behaviour is unchanged. Stage 3
/// switches them to the business-scoped paths under [businessDoc]
/// (MULTI_BUSINESS_SPEC.md §3.2). The business-scoped and platform paths
/// below are not used yet.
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

  /// Storage image folders of the legacy layout (storage.rules today).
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

  // ------------------------------------------------ Store data (legacy root)

  String get products => productsId;
  String product(String productId) => '$products/$productId';

  String get categories => categoriesId;
  String category(String categoryId) => '$categories/$categoryId';

  String get banners => bannersId;
  String banner(String bannerId) => '$banners/$bannerId';

  /// Global age options (stays at the root in the business layout too).
  String get ages => agesId;

  String get users => usersId;
  String user(String uid) => '$users/$uid';

  String cart(String uid) => '${user(uid)}/$cartId';
  String cartItem(String uid, String itemId) => '${cart(uid)}/$itemId';

  String favorites(String uid) => '${user(uid)}/$favoritesId';

  /// A customer's orders (today `Users/{uid}/Orders`).
  String userOrders(String uid) => '${user(uid)}/$ordersId';
  String userOrder(String uid, String orderId) => '${userOrders(uid)}/$orderId';

  /// Collection id for the collection-group query over every customer's
  /// orders (today: every `Orders` collection).
  String get ordersGroup => ordersId;

  /// Path of [orderId] of [uid], as order audits record it in `orderPath`.
  String orderPathOf(String uid, String orderId) => userOrder(uid, orderId);

  /// Price checks written by the onOrderCreated function.
  String get orderAudits => orderAuditsId;
  String orderAudit(String auditId) => '$orderAudits/$auditId';

  /// Admin actions logged by the existing Cloud Functions.
  String get adminAuditLog => 'AdminAuditLog';

  // ---------------------------------------------- Images (Storage, Cloudinary)

  /// Storage folder of one product's images, e.g. `Products/Images/p1/`.
  String productImagesFolder(String productId) => '$legacyProductImagesFolder/$productId/';

  /// Storage folder of category images (ends with '/').
  String get categoryImagesFolder => legacyCategoryImagePrefix;

  /// Storage folder of banner images (ends with '/').
  String get bannerImagesFolder => legacyBannerImagePrefix;

  /// Prefix of every Cloudinary folder: `babli` today, `businesses/{bid}`
  /// after the switch (spec §3.3).
  String get cloudinaryRoot => legacyCloudinaryRoot;

  /// Cloudinary folder for a Storage-style [folder], e.g.
  /// `Products/Images/p1/` -> `babli/Products/Images/p1`.
  String cloudinaryFolder(String folder) => '$cloudinaryRoot/${folder.replaceAll(RegExp(r'/+$'), '')}';

  // ------------------------------------- Business scoped (spec §3.2, unused)

  String get businesses => 'Businesses';
  String get businessDoc => '$businesses/$businessId';
  String get publicProfile => '$businessDoc/Public/profile';
  String get storeSettings => '$businessDoc/Settings/store';

  String get businessUsers => '$businessDoc/$usersId';
  String businessUser(String uid) => '$businessUsers/$uid';
  String businessCart(String uid) => '${businessUser(uid)}/$cartId';
  String businessFavorites(String uid) => '${businessUser(uid)}/$favoritesId';

  String get businessProducts => '$businessDoc/$productsId';
  String get businessCategories => '$businessDoc/$categoriesId';
  String get businessBanners => '$businessDoc/$bannersId';
  String get businessOrders => '$businessDoc/$ordersId';
  String businessOrder(String orderId) => '$businessOrders/$orderId';
  String get businessOrderAudits => '$businessDoc/$orderAuditsId';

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

  String get businessAuditLog => '$businessDoc/AuditLog';
  String get businessStats => '$businessDoc/Stats/summary';

  // --------------------------------------------- Platform (spec §3.1, unused)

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
