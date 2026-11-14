import 'package:babli_fashion/data/admin/bulk/excel_product_spreadsheet_codec.dart';
import 'package:babli_fashion/data/admin/repository/admin_banner_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_dashboard_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_order_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_user_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/product_import_mapping_repository_impl.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/admin/usecases/banner_usecases.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/di/core_registrar.dart';

/// Admin dashboard dependencies. Every admin operation is also enforced by
/// Firestore/Storage security rules and the Cloud Functions, so registering
/// these for all users does not grant any access by itself.
void registerAdminDependencies() {

  // Repositories (lazy so nothing touches Firebase until first use)

  sl.registerLazySingleton<AdminDashboardRepository>(() => AdminDashboardRepositoryImpl(paths: registeredPaths()));
  sl.registerLazySingleton<AdminUserRepository>(() => AdminUserRepositoryImpl(paths: registeredPaths(), flags: registeredFlags()));
  sl.registerLazySingleton<AdminProductRepository>(() => AdminProductRepositoryImpl(paths: registeredPaths()));
  sl.registerLazySingleton<AdminOrderRepository>(() => AdminOrderRepositoryImpl(paths: registeredPaths()));
  sl.registerLazySingleton<AdminBannerRepository>(() => AdminBannerRepositoryImpl(paths: registeredPaths()));
  sl.registerLazySingleton<ProductSpreadsheetCodec>(() => ExcelProductSpreadsheetCodec());
  sl.registerLazySingleton<ProductImportMappingRepository>(() => ProductImportMappingRepositoryImpl(paths: registeredPaths()));

  // Usecases

  sl.registerSingleton<GetDashboardStatsUseCase>(GetDashboardStatsUseCase());

  sl.registerSingleton<GetAdminUsersUseCase>(GetAdminUsersUseCase());
  sl.registerSingleton<GetAdminUserUseCase>(GetAdminUserUseCase());
  sl.registerSingleton<UpdateUserProfileUseCase>(UpdateUserProfileUseCase());
  sl.registerSingleton<SetAccountStatusUseCase>(SetAccountStatusUseCase());
  sl.registerSingleton<DeleteUserUseCase>(DeleteUserUseCase());
  sl.registerSingleton<GetAgeOptionsUseCase>(GetAgeOptionsUseCase());

  sl.registerSingleton<GetAdminProductsUseCase>(GetAdminProductsUseCase());
  sl.registerSingleton<CreateProductDraftUseCase>(CreateProductDraftUseCase());
  sl.registerSingleton<SaveProductUseCase>(SaveProductUseCase());
  sl.registerSingleton<SetProductArchivedUseCase>(SetProductArchivedUseCase());
  sl.registerSingleton<UpdateProductStockUseCase>(UpdateProductStockUseCase());
  sl.registerSingleton<DeleteProductUseCase>(DeleteProductUseCase());
  sl.registerSingleton<UploadProductImageUseCase>(UploadProductImageUseCase());
  sl.registerSingleton<GetAdminCategoriesUseCase>(GetAdminCategoriesUseCase());
  sl.registerSingleton<SaveCategoryUseCase>(SaveCategoryUseCase());
  sl.registerSingleton<DeleteCategoryUseCase>(DeleteCategoryUseCase());
  sl.registerSingleton<UploadCategoryImageUseCase>(UploadCategoryImageUseCase());

  sl.registerSingleton<ReadProductSpreadsheetUseCase>(ReadProductSpreadsheetUseCase());
  sl.registerSingleton<LoadProductImportContextUseCase>(LoadProductImportContextUseCase());
  sl.registerSingleton<PlanProductImportUseCase>(PlanProductImportUseCase());
  sl.registerSingleton<ImportProductsUseCase>(ImportProductsUseCase());
  sl.registerSingleton<BuildProductImportTemplateUseCase>(BuildProductImportTemplateUseCase());
  sl.registerSingleton<GetProductImportMappingUseCase>(GetProductImportMappingUseCase());
  sl.registerSingleton<SaveProductImportMappingUseCase>(SaveProductImportMappingUseCase());

  sl.registerSingleton<GetAdminBannersUseCase>(GetAdminBannersUseCase());
  sl.registerSingleton<SaveBannerUseCase>(SaveBannerUseCase());
  sl.registerSingleton<SetBannerActiveUseCase>(SetBannerActiveUseCase());
  sl.registerSingleton<DeleteBannerUseCase>(DeleteBannerUseCase());
  sl.registerSingleton<UploadBannerImageUseCase>(UploadBannerImageUseCase());

  sl.registerSingleton<GetAdminOrdersUseCase>(GetAdminOrdersUseCase());
  sl.registerSingleton<GetUserOrdersUseCase>(GetUserOrdersUseCase());
  sl.registerSingleton<GetAdminOrderUseCase>(GetAdminOrderUseCase());
  sl.registerSingleton<UpdateOrderStageUseCase>(UpdateOrderStageUseCase());
}
