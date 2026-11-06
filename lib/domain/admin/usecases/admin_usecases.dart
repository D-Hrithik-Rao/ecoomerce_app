import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/service_locator.dart';

import '../entities/admin_order.dart';
import '../entities/admin_user.dart';
import '../entities/dashboard_stats.dart';
import '../entities/product_draft.dart';
import '../product_draft_validator.dart';
import '../repository/admin_repositories.dart';

// ---------------------------------------------------------------- Dashboard

class GetDashboardStatsUseCase implements UseCase<Either<String, DashboardStatsEntity>, dynamic> {
  @override
  Future<Either<String, DashboardStatsEntity>> call({dynamic params}) {
    return sl<AdminDashboardRepository>().getDashboardStats();
  }
}

// -------------------------------------------------------------------- Users

class GetAdminUsersUseCase implements UseCase<Either<String, List<AdminUserEntity>>, dynamic> {
  @override
  Future<Either<String, List<AdminUserEntity>>> call({dynamic params}) {
    return sl<AdminUserRepository>().getUsers();
  }
}

class GetAdminUserUseCase implements UseCase<Either<String, AdminUserEntity>, String> {
  @override
  Future<Either<String, AdminUserEntity>> call({String ? params}) {
    return sl<AdminUserRepository>().getUser(params!);
  }
}

class UpdateUserProfileParams {
  final String userId;
  final UserProfileUpdate update;
  const UpdateUserProfileParams({required this.userId, required this.update});
}

class UpdateUserProfileUseCase implements UseCase<Either<String, AdminUserEntity>, UpdateUserProfileParams> {
  @override
  Future<Either<String, AdminUserEntity>> call({UpdateUserProfileParams ? params}) async {
    var update = params!.update;
    if (update.firstName.trim().isEmpty || update.lastName.trim().isEmpty) {
      return const Left('First and last name are required.');
    }
    if (update.firstName.trim().length > 50 || update.lastName.trim().length > 50) {
      return const Left('Names must be 50 characters or fewer.');
    }
    return sl<AdminUserRepository>().updateProfile(params.userId, update);
  }
}

class SetAccountStatusParams {
  final String userId;
  final AccountStatus status;
  const SetAccountStatusParams({required this.userId, required this.status});
}

class SetAccountStatusUseCase implements UseCase<Either<String, AccountStatusChange>, SetAccountStatusParams> {
  @override
  Future<Either<String, AccountStatusChange>> call({SetAccountStatusParams ? params}) {
    return sl<AdminUserRepository>().setAccountStatus(params!.userId, params.status);
  }
}

class SetAdminRoleParams {
  final String userId;
  final bool isAdmin;
  const SetAdminRoleParams({required this.userId, required this.isAdmin});
}

class SetAdminRoleUseCase implements UseCase<Either<String, bool>, SetAdminRoleParams> {
  @override
  Future<Either<String, bool>> call({SetAdminRoleParams ? params}) {
    return sl<AdminUserRepository>().setAdminRole(params!.userId, params.isAdmin);
  }
}

class DeleteUserUseCase implements UseCase<Either<String, String>, String> {
  @override
  Future<Either<String, String>> call({String ? params}) {
    return sl<AdminUserRepository>().deleteUser(params!);
  }
}

class GetAgeOptionsUseCase implements UseCase<Either<String, List<String>>, dynamic> {
  @override
  Future<Either<String, List<String>>> call({dynamic params}) {
    return sl<AdminUserRepository>().getAgeOptions();
  }
}

// ----------------------------------------------------- Products & categories

class GetAdminProductsUseCase implements UseCase<Either<String, List<ProductEntity>>, dynamic> {
  @override
  Future<Either<String, List<ProductEntity>>> call({dynamic params}) {
    return sl<AdminProductRepository>().getProducts();
  }
}

/// Returns an empty draft with a fresh product id.
class CreateProductDraftUseCase implements UseCase<ProductDraft, dynamic> {
  @override
  Future<ProductDraft> call({dynamic params}) async {
    return ProductDraft.empty(sl<AdminProductRepository>().newProductId());
  }
}

class SaveProductUseCase implements UseCase<Either<String, ProductEntity>, ProductDraft> {
  @override
  Future<Either<String, ProductEntity>> call({ProductDraft ? params}) async {
    var errors = ProductDraftValidator.validate(params!);
    if (errors.isNotEmpty) {
      return Left(errors.values.first);
    }
    return sl<AdminProductRepository>().saveProduct(params);
  }
}

class SetProductArchivedParams {
  final ProductEntity product;
  final bool archived;
  const SetProductArchivedParams({required this.product, required this.archived});
}

class SetProductArchivedUseCase implements UseCase<Either<String, ProductEntity>, SetProductArchivedParams> {
  @override
  Future<Either<String, ProductEntity>> call({SetProductArchivedParams ? params}) {
    return sl<AdminProductRepository>().setArchived(params!.product, params.archived);
  }
}

class UpdateProductStockParams {
  final ProductEntity product;

  /// `null` stops tracking stock for the product.
  final int ? stock;
  const UpdateProductStockParams({required this.product, required this.stock});
}

class UpdateProductStockUseCase implements UseCase<Either<String, ProductEntity>, UpdateProductStockParams> {
  @override
  Future<Either<String, ProductEntity>> call({UpdateProductStockParams ? params}) async {
    if (params!.stock != null && params.stock! < 0) {
      return const Left('Stock cannot be negative.');
    }
    return sl<AdminProductRepository>().updateStock(params.product, params.stock);
  }
}

class DeleteProductUseCase implements UseCase<Either<String, String>, ProductEntity> {
  @override
  Future<Either<String, String>> call({ProductEntity ? params}) {
    return sl<AdminProductRepository>().deleteProduct(params!);
  }
}

class UploadProductImageParams {
  final String productId;
  final Uint8List bytes;
  final String fileName;
  const UploadProductImageParams({required this.productId, required this.bytes, required this.fileName});
}

class UploadProductImageUseCase implements UseCase<Either<String, String>, UploadProductImageParams> {
  /// Matches the 5 MB limit in storage.rules.
  static const maxBytes = 5 * 1024 * 1024;

  @override
  Future<Either<String, String>> call({UploadProductImageParams ? params}) async {
    if (params!.bytes.lengthInBytes > maxBytes) {
      return const Left('Images must be smaller than 5 MB.');
    }
    return sl<AdminProductRepository>().uploadProductImage(
      productId: params.productId,
      bytes: params.bytes,
      fileName: params.fileName,
    );
  }
}

class GetAdminCategoriesUseCase implements UseCase<Either<String, List<CategoryEntity>>, dynamic> {
  @override
  Future<Either<String, List<CategoryEntity>>> call({dynamic params}) {
    return sl<AdminProductRepository>().getCategories();
  }
}

class SaveCategoryUseCase implements UseCase<Either<String, CategoryEntity>, CategoryDraft> {
  @override
  Future<Either<String, CategoryEntity>> call({CategoryDraft ? params}) async {
    var title = params!.title.trim();
    if (title.isEmpty) return const Left('Enter a category name.');
    if (title.length > 40) return const Left('Keep the category name under 40 characters.');
    return sl<AdminProductRepository>().saveCategory(params);
  }
}

class DeleteCategoryUseCase implements UseCase<Either<String, String>, CategoryEntity> {
  @override
  Future<Either<String, String>> call({CategoryEntity ? params}) {
    return sl<AdminProductRepository>().deleteCategory(params!);
  }
}

class UploadCategoryImageParams {
  final Uint8List bytes;
  final String fileName;
  const UploadCategoryImageParams({required this.bytes, required this.fileName});
}

class UploadCategoryImageUseCase implements UseCase<Either<String, String>, UploadCategoryImageParams> {
  @override
  Future<Either<String, String>> call({UploadCategoryImageParams ? params}) async {
    if (params!.bytes.lengthInBytes > UploadProductImageUseCase.maxBytes) {
      return const Left('Images must be smaller than 5 MB.');
    }
    return sl<AdminProductRepository>().uploadCategoryImage(
      bytes: params.bytes,
      fileName: params.fileName,
    );
  }
}

// ------------------------------------------------------------------- Orders

class GetAdminOrdersUseCase implements UseCase<Either<String, List<AdminOrderEntity>>, dynamic> {
  @override
  Future<Either<String, List<AdminOrderEntity>>> call({dynamic params}) {
    return sl<AdminOrderRepository>().getOrders();
  }
}

class GetUserOrdersUseCase implements UseCase<Either<String, List<AdminOrderEntity>>, String> {
  @override
  Future<Either<String, List<AdminOrderEntity>>> call({String ? params}) {
    return sl<AdminOrderRepository>().getUserOrders(params!);
  }
}

class GetAdminOrderParams {
  final String userId;
  final String orderId;
  const GetAdminOrderParams({required this.userId, required this.orderId});
}

class GetAdminOrderUseCase implements UseCase<Either<String, AdminOrderEntity>, GetAdminOrderParams> {
  @override
  Future<Either<String, AdminOrderEntity>> call({GetAdminOrderParams ? params}) {
    return sl<AdminOrderRepository>().getOrder(userId: params!.userId, orderId: params.orderId);
  }
}

class UpdateOrderStageParams {
  final AdminOrderEntity order;
  final OrderStage next;
  final String ? cancelReason;
  const UpdateOrderStageParams({required this.order, required this.next, this.cancelReason});
}

class UpdateOrderStageUseCase implements UseCase<Either<String, AdminOrderEntity>, UpdateOrderStageParams> {
  @override
  Future<Either<String, AdminOrderEntity>> call({UpdateOrderStageParams ? params}) async {
    var reason = params!.cancelReason?.trim() ?? '';
    if (params.next == OrderStage.cancelled && reason.isEmpty) {
      return const Left('Enter a reason for cancelling the order.');
    }
    if (reason.length > 500) {
      return const Left('Keep the cancellation reason under 500 characters.');
    }
    return sl<AdminOrderRepository>().updateStage(
      params.order,
      params.next,
      cancelReason: reason.isEmpty ? null : reason,
    );
  }
}
