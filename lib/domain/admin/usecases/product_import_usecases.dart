import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/service_locator.dart';

import '../bulk/product_import.dart';
import '../bulk/product_import_planner.dart';
import '../bulk/product_spreadsheet_codec.dart';
import '../repository/admin_repositories.dart';

// Bulk product upload: read the file, load the store data, plan (preview),
// then import. See lib/domain/admin/bulk/product_import.dart.

class ReadProductSpreadsheetUseCase implements UseCase<Either<String, SpreadsheetTable>, SpreadsheetFile> {
  @override
  Future<Either<String, SpreadsheetTable>> call({SpreadsheetFile ? params}) async {
    var file = params!;
    if (file.extension == 'xls') {
      return const Left('Old Excel files (.xls) cannot be read. In Excel choose Save As > Excel Workbook (.xlsx), then upload that file.');
    }
    if (!ProductSpreadsheetCodec.supportedExtensions.contains(file.extension)) {
      return const Left('Choose an Excel (.xlsx) or CSV (.csv) file.');
    }
    if (file.bytes.isEmpty) {
      return const Left('The selected file is empty.');
    }
    if (file.bytes.lengthInBytes > ProductSpreadsheetCodec.maxFileBytes) {
      return const Left('The file is larger than 5 MB. Split it into smaller files.');
    }
    return sl<ProductSpreadsheetCodec>().read(file);
  }
}

/// Categories and every product (to match categories and existing SKUs). The
/// products are read from the server, so the preview never plans against an
/// out-of-date offline copy.
class LoadProductImportContextUseCase implements UseCase<Either<String, ProductImportContext>, dynamic> {
  @override
  Future<Either<String, ProductImportContext>> call({dynamic params}) async {
    var repository = sl<AdminProductRepository>();
    var categoriesRequest = repository.getCategories();
    var productsRequest = repository.getProductsFromServer();
    var categories = await categoriesRequest;
    var products = await productsRequest;
    return categories.fold<Either<String, ProductImportContext>>(
      (error) => Left(error),
      (categoryList) => products.fold<Either<String, ProductImportContext>>(
        (error) => Left(error),
        (productList) => Right(ProductImportContext(categories: categoryList, products: productList)),
      ),
    );
  }
}

class PlanProductImportParams {
  final SpreadsheetTable table;
  final String fileName;
  final ProductImportContext context;
  final bool updateExisting;

  const PlanProductImportParams({
    required this.table,
    required this.fileName,
    required this.context,
    required this.updateExisting,
  });
}

/// Builds the preview. Nothing is written.
class PlanProductImportUseCase implements UseCase<ProductImportPlan, PlanProductImportParams> {
  @override
  Future<ProductImportPlan> call({PlanProductImportParams ? params}) async {
    return ProductImportPlanner.plan(
      table: params!.table,
      fileName: params.fileName,
      context: params.context,
      updateExisting: params.updateExisting,
      newProductId: sl<AdminProductRepository>().newProductId,
    );
  }
}

class ImportProductsParams {
  final ProductImportPlan plan;
  final ProductImportProgress ? onProgress;

  const ImportProductsParams({
    required this.plan,
    this.onProgress,
  });
}

/// Saves the plan's create and update rows; invalid and unchanged rows are
/// skipped.
class ImportProductsUseCase implements UseCase<Either<String, ProductImportResult>, ImportProductsParams> {
  @override
  Future<Either<String, ProductImportResult>> call({ImportProductsParams ? params}) async {
    var plan = params!.plan;
    if (plan.fileErrors.isNotEmpty) {
      return Left(plan.fileErrors.first);
    }
    var rows = plan.importableRows;
    if (rows.isEmpty) {
      return const Left('There is nothing to import.');
    }
    return sl<AdminProductRepository>().importProducts(rows, onProgress: params.onProgress);
  }
}

/// The .xlsx template. The category list in it is a convenience, so the
/// template is still built when the categories cannot be loaded.
class BuildProductImportTemplateUseCase implements UseCase<Either<String, Uint8List>, dynamic> {
  @override
  Future<Either<String, Uint8List>> call({dynamic params}) async {
    var categories = await sl<AdminProductRepository>().getCategories();
    return sl<ProductSpreadsheetCodec>().buildTemplate(categories.getOrElse(() => const []));
  }
}
