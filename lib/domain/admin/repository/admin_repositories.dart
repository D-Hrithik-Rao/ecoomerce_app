import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

import '../bulk/product_import.dart';
import '../bulk/product_import_mapping.dart';
import '../entities/admin_order.dart';
import '../entities/admin_user.dart';
import '../entities/banner_draft.dart';
import '../entities/dashboard_stats.dart';
import '../entities/product_draft.dart';

// Admin data access. Implementations live in lib/data/admin and read/write
// the same Firestore collections the customer app uses. Every `Left` carries
// a user-facing error message.

abstract class AdminDashboardRepository {
  Future<Either<String, DashboardStatsEntity>> getDashboardStats();
}

abstract class AdminUserRepository {
  /// All documents in `Users`, sorted by name.
  Future<Either<String, List<AdminUserEntity>>> getUsers();

  Future<Either<String, AdminUserEntity>> getUser(String userId);

  Future<Either<String, AdminUserEntity>> updateProfile(String userId, UserProfileUpdate update);

  /// Writes `accountStatus` to the user's Firestore profile (validated by
  /// firestore.rules). Only when Cloud Functions are enabled
  /// (`FUNCTIONS_ENABLED`) does it go through the setUserAccountStatus
  /// function, which also disables/enables the Firebase Authentication
  /// account (see [AccountStatusChange.authAccountUpdated]). Admins are added
  /// and removed only through Super Admin keys, never here.
  Future<Either<String, AccountStatusChange>> setAccountStatus(String userId, AccountStatus status);

  /// Deletes the Firebase Authentication account and profile data (Cloud
  /// Function; fails with "Available after upgrade" while Cloud Functions are
  /// disabled). Order history is kept as a business record.
  Future<Either<String, String>> deleteUser(String userId);

  /// Values from the existing `Ages` collection, for editing a user's age.
  Future<Either<String, List<String>>> getAgeOptions();
}

abstract class AdminProductRepository {
  /// New `Products` document id, so images can be uploaded before saving.
  String newProductId();

  /// Every product, including archived ones, newest first.
  Future<Either<String, List<ProductEntity>>> getProducts();

  /// Like [getProducts], but always read from the server, never from this
  /// device's offline copy, so the bulk upload compares the file with the
  /// current catalog. Fails when the server can't be reached.
  Future<Either<String, List<ProductEntity>>> getProductsFromServer();

  /// Saves the product. The SKU is checked against the other products on the
  /// server, so saving fails when the server can't be reached.
  Future<Either<String, ProductEntity>> saveProduct(ProductDraft draft);

  Future<Either<String, ProductEntity>> setArchived(ProductEntity product, bool archived);

  Future<Either<String, ProductEntity>> updateStock(ProductEntity product, int ? stock);

  /// Deletes the product document. Its images stay in Storage because past
  /// orders, carts and favorites keep the image URLs in their own copies.
  Future<Either<String, String>> deleteProduct(ProductEntity product);

  /// Uploads to `Products/Images/{productId}/...` and returns the download URL.
  Future<Either<String, String>> uploadProductImage({
    required String productId,
    required Uint8List bytes,
    required String fileName,
  });

  Future<Either<String, List<CategoryEntity>>> getCategories();

  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft);

  /// Fails while any product still uses the category.
  Future<Either<String, String>> deleteCategory(CategoryEntity category);

  /// Uploads to `Categories/Images/...` and returns the download URL.
  Future<Either<String, String>> uploadCategoryImage({
    required Uint8List bytes,
    required String fileName,
  });

  /// Saves the importable rows of a plan (create and update rows, in file
  /// order) with batched writes and reports every row's outcome. Before
  /// writing, the rows' SKUs are looked up again on the server, so a product
  /// added or changed meanwhile is never duplicated or overwritten (those rows
  /// fail with a message; when the server can't be reached, nothing is
  /// written). A failed batch is retried row by row, so one bad row
  /// does not fail the others. Left only when nothing could be attempted,
  /// e.g. when the admin is signed out.
  Future<Either<String, ProductImportResult>> importProducts(
    List<ProductImportRow> rows, {
    ProductImportProgress ? onProgress,
  });
}

/// The bulk upload's saved column matching of this business
/// (`Businesses/{bid}/Settings/importMapping`, admins only).
abstract class ProductImportMappingRepository {
  /// The saved mapping; Right(null) when there is none (or it can not be
  /// read by this app version).
  Future<Either<String, ProductImportMapping ?>> getMapping();

  /// Replaces the saved mapping (stamped with `updatedAt` / `updatedBy`).
  Future<Either<String, ProductImportMapping>> saveMapping(ProductImportMapping mapping);
}

/// Home screen banners in the `Banners` collection.
abstract class AdminBannerRepository {
  /// Every banner, active or not, in display order.
  Future<Either<String, List<BannerEntity>>> getBanners();

  /// Creates ([BannerDraft.bannerId] == null) or updates a banner.
  Future<Either<String, BannerEntity>> saveBanner(BannerDraft draft);

  Future<Either<String, BannerEntity>> setBannerActive(BannerEntity banner, bool active);

  /// Deletes the banner. Its image stays where it was uploaded.
  Future<Either<String, String>> deleteBanner(BannerEntity banner);

  /// Uploads a banner image and returns its URL.
  Future<Either<String, String>> uploadBannerImage({
    required Uint8List bytes,
    required String fileName,
  });
}

abstract class AdminOrderRepository {
  /// Orders of every customer (collection group `Orders`), newest first, with
  /// the customer's name and email joined from `Users`.
  Future<Either<String, List<AdminOrderEntity>>> getOrders();

  Future<Either<String, List<AdminOrderEntity>>> getUserOrders(String userId);

  Future<Either<String, AdminOrderEntity>> getOrder({
    required String userId,
    required String orderId,
  });

  /// Moves the order to [next] if the transition is allowed, updating
  /// `status`, the customer-visible `orderStatus` timeline and `updatedAt`.
  Future<Either<String, AdminOrderEntity>> updateStage(
    AdminOrderEntity order,
    OrderStage next, {
    String ? cancelReason,
  });
}
