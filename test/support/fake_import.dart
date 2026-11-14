import 'dart:async';
import 'dart:typed_data';

import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_spreadsheet_files.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';

import 'fake_repositories.dart';
import 'sample_data.dart';

/// A products file with every kind of row, and the plan the real planner
/// makes for it against [SampleData]: 3 new rows (two with warnings), 1
/// update, 1 unchanged and 2 rows with errors.
class ImportSamples {
  static const fileName = 'babli-products-october.xlsx';

  static SpreadsheetFile get file => SpreadsheetFile(
    fileName: fileName,
    bytes: Uint8List.fromList(const [0x50, 0x4B, 0x03, 0x04]),
  );

  static const longTitle = 'Floral Wrap Midi Dress with Flutter Sleeves, Tie Waist and Side Pockets';

  static final table = SpreadsheetTable(
    sheetName: 'Products',
    headerRowNumber: 1,
    headers: const [
      'SKU *', 'Title *', 'Category *', 'Gender *', 'Price *', 'Discounted price', 'Stock',
      'Sizes *', 'Colors *', 'Image URLs *', 'Description', 'Hidden', 'Supplier',
    ],
    rows: [
      SpreadsheetRow(rowNumber: 2, cells: [
        'BF-POLO-010', 'Pique Polo Shirt', 'Men', 'Men', '1299', '999', '18', 'S, M, L, XL',
        'Navy, White', SampleData.image('import-polo'), 'Breathable cotton pique polo.', 'No', 'Acme',
      ]),
      const SpreadsheetRow(rowNumber: 3, cells: [
        'BF-TSHIRT-001', '', '', '', '899', '', '30', '', '', '', '', '', '',
      ]),
      const SpreadsheetRow(rowNumber: 4, cells: [
        'BF-JACKET-002', 'Denim Jacket', '', '', '3499', '', '', '', '', '', '', '', '',
      ]),
      SpreadsheetRow(rowNumber: 5, cells: [
        'BF-SCARF-011', 'Silk Scarf', 'Accessories', 'Women', '', '', '', 'One size', 'Red',
        SampleData.image('import-scarf'), '', '', '',
      ]),
      SpreadsheetRow(rowNumber: 6, cells: [
        '', 'Linen Shirt', 'Men', 'Men', '1599', '', '', 'M, L', 'White',
        SampleData.image('import-linen'), '', '', '',
      ]),
      SpreadsheetRow(rowNumber: 7, cells: [
        'BF-KNIT-012', 'Knit Sweater', 'Women', 'Women', '2799', '', '9', 'S, M', 'Beige',
        SampleData.image('import-knit'), '', '', '',
      ]),
      const SpreadsheetRow(rowNumber: 8, cells: [
        'BF-DRESS-013', longTitle, 'Women', 'Women', '2499', '1999', '', 'XS, S, M, L', 'Pink, Navy',
        'https://drive.google.com/file/d/1AbCdEf/view', '', '', '',
      ]),
    ],
  );

  static ProductImportContext get storeData =>
    ProductImportContext(categories: SampleData.categories, products: SampleData.products);

  /// What the real planner makes of [params]. New products get the ids
  /// import-1, import-2, ... in file order.
  static ProductImportPlan planFor(PlanProductImportParams params) {
    var next = 0;
    return params.plan(() => 'import-${++next}');
  }

  /// The plan for [table] against [SampleData]; with [updateExisting] off the
  /// rows whose SKU is in the catalog are errors.
  static ProductImportPlan plan({bool updateExisting = true}) {
    return planFor(PlanProductImportParams(
      table: table,
      fileName: fileName,
      context: storeData,
      updateExisting: updateExisting,
    ));
  }

  /// A template file the planner refuses as a whole: Price and MRP name the
  /// same column. (A file without a required column goes to "Match your
  /// columns" instead.)
  static const fileErrorTable = SpreadsheetTable(
    sheetName: 'Price list',
    headerRowNumber: 1,
    headers: ['SKU', 'Title', 'Category', 'Gender', 'Price', 'MRP', 'Sizes', 'Colors', 'Image URLs'],
    rows: [
      SpreadsheetRow(rowNumber: 2, cells: ['BF-POLO-010', 'Pique Polo Shirt', 'Men', 'Men', '1299', '1499', 'M',
        'Navy', 'https://example.com/polo.jpg']),
    ],
  );
}

/// File dialogs for tests: [pick] is what the next "Choose file" returns.
class FakeSpreadsheetFiles extends AdminSpreadsheetFiles {
  /// A chosen file, a picker error (Left) or null when the admin cancels.
  Either<String, SpreadsheetFile> ? pick;

  /// Right(true) saved, Right(false) cancelled, Left failed.
  Either<String, bool> saveResult;

  /// When set, the file window stays open until this completes.
  Completer<void> ? windowOpen;

  /// When set, the pick then reports that the chosen file is still being
  /// opened (like Android while it copies a file from Google Drive) and
  /// returns [pick] once this completes.
  Completer<void> ? opening;

  int picks = 0;
  final List<(String, Uint8List)> saves = [];

  FakeSpreadsheetFiles({this.pick, this.saveResult = const Right(true)});

  @override
  Future<Either<String, SpreadsheetFile>?> pickSpreadsheet({void Function() ? onOpening}) async {
    picks++;
    var window = windowOpen;
    if (window != null) await window.future;
    var copying = opening;
    if (copying != null) {
      onOpening?.call();
      await copying.future;
    }
    return pick;
  }

  @override
  Future<Either<String, bool>> saveFile({required String fileName, required Uint8List bytes}) async {
    saves.add((fileName, bytes));
    return saveResult;
  }
}

class FakeProductSpreadsheetCodec extends ProductSpreadsheetCodec {
  Either<String, SpreadsheetTable> readResult;
  final List<SpreadsheetFile> reads = [];
  final Uint8List template = Uint8List.fromList(const [0x50, 0x4B, 0x05, 0x06]);
  final List<List<CategoryEntity>> templates = [];

  FakeProductSpreadsheetCodec(this.readResult);

  @override
  Future<Either<String, SpreadsheetTable>> read(SpreadsheetFile file) async {
    reads.add(file);
    return readResult;
  }

  @override
  Future<Either<String, Uint8List>> buildTemplate(List<CategoryEntity> categories) async {
    templates.add(categories);
    return Right(template);
  }
}

/// Records the planner calls; plans with the real planner unless a test
/// passes another [planner].
class FakePlanProductImportUseCase implements PlanProductImportUseCase {
  ProductImportPlan Function(PlanProductImportParams params) planner;
  final List<PlanProductImportParams> calls = [];

  FakePlanProductImportUseCase(this.planner);

  @override
  Future<ProductImportPlan> call({PlanProductImportParams ? params}) async {
    calls.add(params!);
    return planner(params);
  }
}

/// Admin product repository whose import can pause before any progress
/// ([holdBeforeProgress]) or half way ([hold]), fail some rows ([failures])
/// or fail as a whole ([importError]).
class ScriptedImportRepository extends FakeAdminProductRepository {
  /// Row number -> why that row failed.
  Map<int, String> failures = {};
  Completer<void> ? hold;

  /// Pauses before the first progress report, like the real repository
  /// while it saves the first batch of rows.
  Completer<void> ? holdBeforeProgress;
  String ? importError;

  /// When set, loading the products fails with this message.
  String ? productsError;

  /// Categories created through [saveCategory], oldest first.
  final List<CategoryDraft> createdCategories = [];

  /// When set, creating a category fails with this message.
  String ? categoryError;

  @override
  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft) async {
    var error = categoryError;
    if (error != null) return Left(error);
    createdCategories.add(draft);
    var id = draft.title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
    return Right(CategoryEntity(categoryId: id, title: draft.title, image: draft.image));
  }

  @override
  Future<Either<String, List<ProductEntity>>> getProducts() async {
    var error = productsError;
    if (error != null) return Left(error);
    return super.getProducts();
  }

  @override
  Future<Either<String, ProductImportResult>> importProducts(List<ProductImportRow> rows, {ProductImportProgress ? onProgress}) async {
    importedRows.add(rows);
    var error = importError;
    if (error != null) return Left(error);
    var first = holdBeforeProgress;
    if (first != null) await first.future;
    onProgress?.call(rows.length ~/ 2, rows.length);
    var pause = hold;
    if (pause != null) await pause.future;
    onProgress?.call(rows.length, rows.length);
    return Right(ProductImportResult([
      for (var row in rows)
        ProductImportOutcome(
          rowNumber: row.rowNumber,
          sku: row.sku,
          title: row.title,
          action: row.action,
          productId: row.draft!.productId,
          error: failures[row.rowNumber],
        ),
    ]));
  }
}

class FakeImport {
  final FakeSpreadsheetFiles files;
  final FakeProductSpreadsheetCodec codec;
  final FakePlanProductImportUseCase planner;
  final ScriptedImportRepository repository;
  final FakeProductImportMappingRepository mappings;

  const FakeImport(this.files, this.codec, this.planner, this.repository, this.mappings);
}

/// Registers the bulk upload fakes after setUpFakeDependencies: the import
/// page then uses [FakeSpreadsheetFiles] (even when opened from the Products
/// page), and the real use cases read [ImportSamples.table] (or [read]), plan
/// with [planner] (default: the real planner, see [ImportSamples.planFor])
/// and import into a [ScriptedImportRepository].
FakeImport setUpFakeImport({
  Either<String, SpreadsheetFile> ? pick,
  Either<String, SpreadsheetTable> ? read,
  ProductImportPlan Function(PlanProductImportParams params) ? planner,
}) {
  var files = FakeSpreadsheetFiles(pick: pick ?? Right(ImportSamples.file));
  var codec = FakeProductSpreadsheetCodec(read ?? Right(ImportSamples.table));
  var plan = FakePlanProductImportUseCase(planner ?? ImportSamples.planFor);
  var repository = ScriptedImportRepository();
  var mappings = FakeProductImportMappingRepository();
  sl.registerSingleton<AdminSpreadsheetFiles>(files);
  sl.registerSingleton<ProductSpreadsheetCodec>(codec);
  sl.registerSingleton<PlanProductImportUseCase>(plan);
  sl.registerSingleton<AdminProductRepository>(repository);
  sl.registerSingleton<ProductImportMappingRepository>(mappings);
  return FakeImport(files, codec, plan, repository, mappings);
}
