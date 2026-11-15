import 'dart:typed_data';

import 'package:babli_fashion/data/admin/bulk/excel_product_spreadsheet_codec.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/data/order/models/add_to_cart_req.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/admin/entities/banner_draft.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';
import 'package:babli_fashion/domain/business/entities/amc.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:babli_fashion/domain/business/entities/integration.dart';
import 'package:babli_fashion/domain/business/entities/store_settings.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/domain/order/entities/checkout_quote.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/domain/category/repository/category.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/repository/order.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/repository/product.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';

import 'sample_data.dart';

class FakeAuthRepository extends AuthRepository {
  bool loggedIn;
  bool admin;
  AccountStatus status;

  /// Overrides what the server says about the session (e.g. disabled).
  SessionCheck ? session;

  FakeAuthRepository({this.loggedIn = true, this.admin = false, this.status = AccountStatus.active});

  @override
  Future<Either> signup(UserCreationReq user) async => const Right('Sign up was successfull');
  @override
  Future<Either> signin(UserSigninReq user) async => const Right('Sign in was successfull');
  @override
  Future<Either> getAges() async => const Right([]);
  @override
  Future<Either> sendPasswordResetEmail(String email) async => const Right('Password reset email is sent');
  @override
  Future<bool> isLoggedIn() async => loggedIn;
  @override
  Future<Either> getUser() async => Right(SampleData.user);
  @override
  Future<bool> isAdmin({bool forceRefresh = false}) async => admin;
  @override
  Future<SessionCheck> checkSession() async {
    if (!loggedIn) return SessionCheck.expired;
    return session ?? (admin ? SessionCheck.admin : SessionCheck.customer);
  }
  @override
  Future<AccountStatus> getAccountStatus() async => status;
  @override
  Future<Either> signOut() async {
    loggedIn = false;
    return const Right('Signed out');
  }
  @override
  String ? currentUserId() => admin ? SampleData.adminUid : SampleData.user.userId;
}

class FakeCategoryRepository extends CategoryRepository {
  FeaturedCategoriesEntity featured = const FeaturedCategoriesEntity();

  @override
  Future<Either> getCategories() async => Right(SampleData.categories);
  @override
  Future<Either> getFeaturedCategories() async => Right(featured);
}

class FakeProductRepository extends ProductRepository {
  List<ProductEntity> get _visible => SampleData.products.where((p) => !p.archived).toList();

  @override
  Future<Either> getTopSelling() async => Right(_visible.where((p) => p.salesNumber >= 20).toList());
  @override
  Future<Either> getNewIn() async => Right(_visible);
  @override
  Future<Either> getProductsByCategoryId(String categoryId) async =>
    Right(_visible.where((p) => p.categoryId == categoryId).toList());
  @override
  Future<Either> getProductsByTitle(String title) async =>
    Right(_visible.where((p) => p.title.toLowerCase().contains(title.toLowerCase())).toList());
  @override
  Future<Either> addOrRemoveFavoriteProduct(ProductEntity product) async => const Right(true);
  @override
  Future<bool> isFavorite(String productId) async => productId == 'p1';
  @override
  Future<Either> getFavoritesProducts() async => Right(_visible.take(3).toList());
}

class FakeOrderRepository extends OrderRepository {
  @override
  Future<Either> addToCart(AddToCartReq addToCartReq) async => const Right('Add to cart was successfully');
  @override
  Future<Either> getCartProducts() async => Right(SampleData.cart);
  @override
  Future<Either> removeCartProduct(String id) async => const Right('Product removed successfully');
  @override
  Future<Either> orderRegistration(OrderRegistrationReq order) async => const Right('Order registered successfully');
  @override
  Future<Either> getOrders() async => Right(SampleData.customerOrders);
}

class FakeAdminDashboardRepository extends AdminDashboardRepository {
  @override
  Future<Either<String, DashboardStatsEntity>> getDashboardStats() async => Right(SampleData.dashboardStats());
}

class FakeAdminUserRepository extends AdminUserRepository {
  @override
  Future<Either<String, List<AdminUserEntity>>> getUsers() async => Right(SampleData.adminUsers);
  @override
  Future<Either<String, AdminUserEntity>> getUser(String userId) async =>
    Right(SampleData.adminUsers.firstWhere((u) => u.userId == userId));
  @override
  Future<Either<String, AdminUserEntity>> updateProfile(String userId, UserProfileUpdate update) async =>
    Right((await getUser(userId)).getOrElse(() => SampleData.adminUsers.first)
      .copyWith(firstName: update.firstName, lastName: update.lastName, gender: update.gender, age: update.age));
  @override
  Future<Either<String, AccountStatusChange>> setAccountStatus(String userId, AccountStatus status) async =>
    Right(AccountStatusChange(status: status, authAccountUpdated: false));
  @override
  Future<Either<String, String>> deleteUser(String userId) async => const Right('Account deleted.');
  @override
  Future<Either<String, List<String>>> getAgeOptions() async => const Right(SampleData.ageOptions);
}

class FakeAdminProductRepository extends AdminProductRepository {
  /// Drafts passed to [saveProduct], oldest first.
  final List<ProductDraft> savedDrafts = [];

  /// When set, [saveProduct] fails with this message (e.g. an SKU that is
  /// already used).
  String ? saveError;

  /// Rows passed to each [importProducts] call.
  final List<List<ProductImportRow>> importedRows = [];

  /// Number of [getProducts] calls.
  int productLoads = 0;

  @override
  String newProductId() => 'new-product-id';
  @override
  Future<Either<String, List<ProductEntity>>> getProducts() async {
    productLoads++;
    return Right(SampleData.products);
  }
  /// Same as [getProducts], so fakes that override it cover both reads.
  @override
  Future<Either<String, List<ProductEntity>>> getProductsFromServer() => getProducts();
  @override
  Future<Either<String, ProductEntity>> saveProduct(ProductDraft draft) async {
    savedDrafts.add(draft);
    var error = saveError;
    if (error != null) return Left(error);
    return Right(SampleData.products.first);
  }
  @override
  Future<Either<String, ProductEntity>> setArchived(ProductEntity product, bool archived) async => Right(product);
  @override
  Future<Either<String, ProductEntity>> updateStock(ProductEntity product, int ? stock) async => Right(product);
  @override
  Future<Either<String, String>> deleteProduct(ProductEntity product) async => const Right('Product deleted');
  @override
  Future<Either<String, String>> uploadProductImage({required String productId, required Uint8List bytes, required String fileName}) async =>
    Right(SampleData.image('upload'));
  @override
  Future<Either<String, List<CategoryEntity>>> getCategories() async => Right(SampleData.categories);
  @override
  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft) async => Right(SampleData.categories.first);
  @override
  Future<Either<String, String>> deleteCategory(CategoryEntity category) async =>
    const Left('This category still has products. Move or delete them first.');
  @override
  Future<Either<String, String>> uploadCategoryImage({required Uint8List bytes, required String fileName}) async =>
    Right(SampleData.image('category-upload'));
  @override
  Future<Either<String, ProductImportResult>> importProducts(List<ProductImportRow> rows, {ProductImportProgress ? onProgress}) async {
    importedRows.add(rows);
    onProgress?.call(rows.length, rows.length);
    return Right(ProductImportResult([
      for (var row in rows)
        ProductImportOutcome(
          rowNumber: row.rowNumber,
          sku: row.sku,
          title: row.title,
          action: row.action,
          productId: row.draft!.productId,
        ),
    ]));
  }
}

class FakeBannerRepository extends BannerRepository {
  /// Banners returned to the store; defaults to the active sample banners.
  List<BannerEntity> ? banners;

  @override
  Future<Either<String, List<BannerEntity>>> getActiveBanners() async =>
    Right(banners ?? SampleData.banners.where((b) => b.active).toList());
}

class FakeAdminBannerRepository extends AdminBannerRepository {
  final List<BannerDraft> savedDrafts = [];

  @override
  Future<Either<String, List<BannerEntity>>> getBanners() async => Right(SampleData.banners);
  @override
  Future<Either<String, BannerEntity>> saveBanner(BannerDraft draft) async {
    savedDrafts.add(draft);
    return Right(BannerEntity(
      bannerId: draft.bannerId ?? 'new-banner',
      title: draft.title,
      subtitle: draft.subtitle,
      buttonText: draft.buttonText,
      image: draft.image,
      categoryId: draft.categoryId,
      active: draft.active,
      order: draft.order,
    ));
  }
  @override
  Future<Either<String, BannerEntity>> setBannerActive(BannerEntity banner, bool active) async => Right(BannerEntity(
    bannerId: banner.bannerId,
    title: banner.title,
    subtitle: banner.subtitle,
    buttonText: banner.buttonText,
    image: banner.image,
    categoryId: banner.categoryId,
    active: active,
    order: banner.order,
  ));
  @override
  Future<Either<String, String>> deleteBanner(BannerEntity banner) async => const Right('The banner was deleted.');
  @override
  Future<Either<String, String>> uploadBannerImage({required Uint8List bytes, required String fileName}) async =>
    Right(SampleData.image('banner-upload'));
}

class FakeAdminOrderRepository extends AdminOrderRepository {
  @override
  Future<Either<String, List<AdminOrderEntity>>> getOrders() async => Right(SampleData.adminOrders);
  @override
  Future<Either<String, List<AdminOrderEntity>>> getUserOrders(String userId) async =>
    Right(SampleData.adminOrders.where((o) => o.userId == userId).toList());
  @override
  Future<Either<String, AdminOrderEntity>> getOrder({required String userId, required String orderId}) async =>
    Right(SampleData.adminOrders.firstWhere((o) => o.orderId == orderId));
  @override
  Future<Either<String, AdminOrderEntity>> updateStage(AdminOrderEntity order, OrderStage next, {String ? cancelReason}) async =>
    Right(order.copyWith(stage: next, hasStoredStatus: true, cancelReason: cancelReason));
}

class FakeBrandingRepository extends BrandingRepository {
  BrandingEntity branding;
  bool storeClosed;
  String ? lockReason;

  FakeBrandingRepository({this.branding = BrandingEntity.defaults, this.storeClosed = false, this.lockReason});

  @override
  Future<BrandingEntity> getBranding() async => branding;
  @override
  Future<bool> isStoreClosedForEveryone() async => storeClosed;
  @override
  Future<String ?> getLockReason() async => lockReason;
}

class FakeCheckoutRepository extends CheckoutRepository {
  /// Settings/store and Integrations/cod as checkout reads them. Default:
  /// ₹99 shipping, COD on without a charge or limit (Babli today).
  Map<String, dynamic> ? storeSettings = {'shippingFee': 99, 'freeShippingAbove': null};
  Map<String, dynamic> ? cod = {
    'allowed': true, 'enabled': true, 'status': 'on',
    'settings': {'extraCharge': 0, 'maxOrderValue': null},
  };

  @override
  Future<CheckoutQuote> getQuote(double subtotal) async =>
    CheckoutQuote.fromDocuments(subtotal, storeSettings: storeSettings, cod: cod);
}

class FakeAdminSettingsRepository extends AdminSettingsRepository {
  StoreSettingsEntity store = const StoreSettingsEntity(
    shippingFee: 99, freeShippingAbove: 1500, contactEmail: 'hello@babli.test', contactPhone: '+91 98765 43210');
  List<IntegrationEntity> integrations = const [
    IntegrationEntity(providerId: 'cod', name: 'Cash on Delivery', allowed: true, enabled: true,
      settings: {'extraCharge': 20, 'maxOrderValue': 5000}),
    IntegrationEntity(providerId: 'razorpay', name: 'Razorpay', category: 'payment', available: false,
      description: 'Cards, UPI and netbanking.'),
  ];
  AmcOverview amc = SampleData.amcOverview;
  final List<StoreSettingsEntity> savedStore = [];
  final List<IntegrationEntity> savedIntegrations = [];
  String ? saveError;

  @override
  Future<Either<String, StoreSettingsEntity>> getStoreSettings() async => Right(store);
  @override
  Future<Either<String, StoreSettingsEntity>> saveStoreSettings(StoreSettingsEntity settings) async {
    if (saveError != null) return Left(saveError!);
    savedStore.add(settings);
    store = settings;
    return Right(settings);
  }
  @override
  Future<Either<String, List<IntegrationEntity>>> getIntegrations() async => Right(integrations);
  @override
  Future<Either<String, IntegrationEntity>> saveIntegration(IntegrationEntity integration) async {
    if (saveError != null) return Left(saveError!);
    savedIntegrations.add(integration);
    return Right(integration);
  }
  @override
  Future<Either<String, AmcOverview>> getAmc() async => Right(amc);

  FeaturedCategoriesEntity featured = const FeaturedCategoriesEntity();
  final List<FeaturedCategoriesEntity> savedFeatured = [];

  @override
  Future<Either<String, FeaturedCategoriesEntity>> getFeaturedCategories() async => Right(featured);
  @override
  Future<Either<String, FeaturedCategoriesEntity>> saveFeaturedCategories(FeaturedCategoriesEntity settings) async {
    if (saveError != null) return Left(saveError!);
    savedFeatured.add(settings);
    featured = settings;
    return Right(settings);
  }
}

/// The saved column matching of the business, in memory.
class FakeProductImportMappingRepository extends ProductImportMappingRepository {
  ProductImportMapping ? saved;
  final List<ProductImportMapping> saves = [];
  String ? loadError;
  String ? saveError;
  int loads = 0;

  @override
  Future<Either<String, ProductImportMapping ?>> getMapping() async {
    loads++;
    var error = loadError;
    return error != null ? Left(error) : Right(saved);
  }

  @override
  Future<Either<String, ProductImportMapping>> saveMapping(ProductImportMapping mapping) async {
    var error = saveError;
    if (error != null) return Left(error);
    saves.add(mapping);
    saved = mapping;
    return Right(mapping);
  }
}

/// Registers the app's real use cases and cubit dependencies with fake
/// repositories underneath, so screens run their normal code paths without
/// Firebase.
Future<FakeAuthRepository> setUpFakeDependencies({bool admin = false, bool loggedIn = true}) async {
  await sl.reset();
  await initializeDependencies();
  sl.allowReassignment = true;
  var auth = FakeAuthRepository(admin: admin, loggedIn: loggedIn);
  sl.registerSingleton<AuthRepository>(auth);
  sl.registerSingleton<CategoryRepository>(FakeCategoryRepository());
  sl.registerSingleton<ProductRepository>(FakeProductRepository());
  sl.registerSingleton<OrderRepository>(FakeOrderRepository());
  sl.registerSingleton<AdminDashboardRepository>(FakeAdminDashboardRepository());
  sl.registerSingleton<AdminUserRepository>(FakeAdminUserRepository());
  sl.registerSingleton<AdminProductRepository>(FakeAdminProductRepository());
  sl.registerSingleton<AdminOrderRepository>(FakeAdminOrderRepository());
  sl.registerSingleton<BannerRepository>(FakeBannerRepository());
  sl.registerSingleton<AdminBannerRepository>(FakeAdminBannerRepository());
  sl.registerSingleton<BrandingRepository>(FakeBrandingRepository());
  sl.registerSingleton<CheckoutRepository>(FakeCheckoutRepository());
  sl.registerSingleton<AdminSettingsRepository>(FakeAdminSettingsRepository());
  sl.registerSingleton<ProductImportMappingRepository>(FakeProductImportMappingRepository());
  // The real codec, reading on the test isolate: a result from a background
  // isolate never arrives inside testWidgets' fake clock.
  sl.registerSingleton<ProductSpreadsheetCodec>(ExcelProductSpreadsheetCodec(runInBackground: false));
  return auth;
}
