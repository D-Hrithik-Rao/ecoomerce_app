import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/service_locator.dart';

import 'package:babli_fashion/domain/category/entity/category.dart';

import '../bulk/product_import.dart';
import '../bulk/product_import_mapper.dart';
import '../bulk/product_import_mapping.dart';
import '../bulk/product_import_planner.dart';
import '../bulk/product_spreadsheet_codec.dart';
import '../entities/product_draft.dart';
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

  /// For a file that is not the template: how its columns become products.
  /// Null plans the template's columns.
  final ProductImportMapping ? mapping;

  const PlanProductImportParams({
    required this.table,
    required this.fileName,
    required this.context,
    required this.updateExisting,
    this.mapping,
  });

  /// [ProductImportPlanner] for the template, [ProductImportMapper] with a
  /// [mapping].
  ProductImportPlan plan(String Function() newProductId) {
    var mapping = this.mapping;
    if (mapping == null) {
      return ProductImportPlanner.plan(
        table: table,
        fileName: fileName,
        context: context,
        updateExisting: updateExisting,
        newProductId: newProductId,
      );
    }
    return ProductImportMapper.plan(
      table: table,
      fileName: fileName,
      mapping: mapping,
      context: context,
      updateExisting: updateExisting,
      newProductId: newProductId,
    );
  }
}

/// Builds the preview. Nothing is written.
class PlanProductImportUseCase implements UseCase<ProductImportPlan, PlanProductImportParams> {
  @override
  Future<ProductImportPlan> call({PlanProductImportParams ? params}) async {
    return params!.plan(sl<AdminProductRepository>().newProductId);
  }
}

/// The business's saved column matching (Right(null) when there is none).
class GetProductImportMappingUseCase implements UseCase<Either<String, ProductImportMapping ?>, dynamic> {
  @override
  Future<Either<String, ProductImportMapping ?>> call({dynamic params}) {
    return sl<ProductImportMappingRepository>().getMapping();
  }
}

/// Saves the column matching for the next file with the same layout.
class SaveProductImportMappingUseCase implements UseCase<Either<String, ProductImportMapping>, ProductImportMapping> {
  @override
  Future<Either<String, ProductImportMapping>> call({ProductImportMapping ? params}) {
    return sl<ProductImportMappingRepository>().saveMapping(params!);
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
/// skipped. The new categories of a column matching
/// ([ProductImportPlan.newCategories]) that the rows use are created first,
/// through the same path as the Categories screen, and the rows then point
/// at them; the result lists them ([ProductImportResult.createdCategories]).
/// When a category can not be created nothing else is written.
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
    var repository = sl<AdminProductRepository>();

    var needed = {
      for (var row in rows) ...[
        if (ProductImportCategories.isNew(row.draft!.categoryId)) row.draft!.categoryId,
        if (ProductImportCategories.isNewSub(row.draft!.subcategoryId)) row.draft!.subcategoryId,
      ],
    };
    // Categories first, then the subcategories under them.
    var created = <String, CategoryEntity>{};
    var ordered = [
      for (var category in plan.newCategories) if (!category.isSubcategory) category,
      for (var category in plan.newCategories) if (category.isSubcategory) category,
    ];
    for (var category in ordered) {
      if (!needed.contains(category.categoryId)) continue;
      var parentId = category.parentId;
      if (ProductImportCategories.isNew(parentId)) parentId = created[parentId]?.categoryId ?? '';
      if (category.isSubcategory && parentId.isEmpty) continue;
      var saved = await repository.saveCategory(
        CategoryDraft(categoryId: null, title: category.title, image: '', parentId: parentId));
      String ? error;
      saved.fold((message) => error = message, (value) => created[category.categoryId] = value);
      if (error != null) {
        var what = category.isSubcategory ? 'subcategory' : 'category';
        return Left('The $what "${category.title}" could not be created, so no products were imported. $error');
      }
    }
    if (needed.isNotEmpty) {
      rows = [
        for (var row in rows)
          if (_withCreated(row, created) case var updated?) updated,
      ];
      if (rows.isEmpty) return const Left('There is nothing to import.');
    }

    var result = await repository.importProducts(rows, onProgress: params.onProgress);
    return result.map((imported) => imported.withCreatedCategories(created));
  }

  /// [row] pointing at the categories created for its provisional ids; null
  /// when one of them was not created.
  static ProductImportRow ? _withCreated(ProductImportRow row, Map<String, CategoryEntity> created) {
    var draft = row.draft!;
    var categoryId = draft.categoryId;
    var subcategoryId = draft.subcategoryId;
    if (ProductImportCategories.isNew(categoryId)) {
      var category = created[categoryId];
      if (category == null) return null;
      categoryId = category.categoryId;
    }
    if (ProductImportCategories.isNewSub(subcategoryId)) {
      var subcategory = created[subcategoryId];
      if (subcategory == null) return null;
      subcategoryId = subcategory.categoryId;
    }
    if (categoryId == draft.categoryId && subcategoryId == draft.subcategoryId) return row;
    return row.withDraft(draft.copyWith(categoryId: categoryId, subcategoryId: subcategoryId));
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
