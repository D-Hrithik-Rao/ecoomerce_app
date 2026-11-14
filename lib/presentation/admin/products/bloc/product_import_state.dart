import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';

abstract class ProductImportState {}

/// Explains the steps: download the template, then choose a file.
class ProductImportStart extends ProductImportState {
  /// The template is being built or the save dialog is open.
  final bool preparingTemplate;

  ProductImportStart({this.preparingTemplate = false});
}

/// A file was chosen and the device is still copying it into the app before
/// it can be read (Android does this for every file; a file stored in Google
/// Drive is downloaded first). Its name is not known yet.
class ProductImportOpening extends ProductImportState {}

/// The chosen file is being read, then its rows are checked against the
/// store's products and categories.
class ProductImportReading extends ProductImportState {
  final String fileName;

  /// False while the file is read, true while its rows are checked.
  final bool checking;

  /// Rows found in the file (known while checking).
  final int ? rowCount;

  ProductImportReading({
    required this.fileName,
    this.checking = false,
    this.rowCount,
  });
}

/// The file is not the template (e.g. an ERP export): the admin matches its
/// columns to the product fields ("Match your columns"). Nothing is saved
/// yet.
class ProductImportMappingStep extends ProductImportState {
  final String fileName;

  /// The file read with the chosen header row.
  final SpreadsheetTable table;

  /// Store categories and products (categories for the value matches).
  final ProductImportContext storeData;
  final ProductImportMapping mapping;

  /// What must be chosen before the preview ([ProductImportMapper.problems]).
  final List<String> problems;

  /// Products the file makes with [mapping] (after grouping).
  final int productCount;

  /// The mapping started from the business's saved one.
  final bool fromSaved;

  /// Why the saved mapping could not be loaded, or null.
  final String ? savedMappingError;

  /// The preview is being made.
  final bool planning;

  ProductImportMappingStep({
    required this.fileName,
    required this.table,
    required this.storeData,
    required this.mapping,
    required this.problems,
    required this.productCount,
    this.fromSaved = false,
    this.savedMappingError,
    this.planning = false,
  });

  bool get canContinue => problems.isEmpty && !planning;

  ProductImportMappingStep copyWith({bool ? planning}) => ProductImportMappingStep(
    fileName: fileName,
    table: table,
    storeData: storeData,
    mapping: mapping,
    problems: problems,
    productCount: productCount,
    fromSaved: fromSaved,
    savedMappingError: savedMappingError,
    planning: planning ?? this.planning,
  );
}

/// What importing the file will do, row by row. Nothing is saved yet.
class ProductImportPreview extends ProductImportState {
  final String fileName;

  /// The file's rows, kept so the preview can be rebuilt (e.g. when
  /// "Update existing products" is switched) without reading it again.
  final SpreadsheetTable table;

  /// Store categories and products the plan was made with.
  final ProductImportContext storeData;
  final ProductImportPlan plan;

  /// The column matching of a file that is not the template; null for the
  /// template.
  final ProductImportMapping ? mapping;

  /// [mapping] is the business's saved one, used without asking because the
  /// file has the same layout.
  final bool usedSavedMapping;

  ProductImportPreview({
    required this.fileName,
    required this.table,
    required this.storeData,
    required this.plan,
    this.mapping,
    this.usedSavedMapping = false,
  });

  ProductImportPreview copyWith({ProductImportPlan ? plan}) {
    return ProductImportPreview(
      fileName: fileName,
      table: table,
      storeData: storeData,
      plan: plan ?? this.plan,
      mapping: mapping,
      usedSavedMapping: usedSavedMapping,
    );
  }
}

/// Saving the plan's new and updated products.
class ProductImportImporting extends ProductImportState {
  final ProductImportPlan plan;

  /// Rows written or failed so far, out of [total].
  final int done;
  final int total;

  ProductImportImporting({
    required this.plan,
    required this.done,
    required this.total,
  });

  /// 0 to 1.
  double get progress => total <= 0 ? 0 : (done / total).clamp(0, 1).toDouble();
}

/// The import ran; [result] has every imported row's outcome.
class ProductImportFinished extends ProductImportState {
  final ProductImportPlan plan;
  final ProductImportResult result;

  /// Column-matched files: null when the matching was saved for the next
  /// file, otherwise why it was not. Always null for the template.
  final String ? mappingSaveError;

  ProductImportFinished({
    required this.plan,
    required this.result,
    this.mappingSaveError,
  });
}

/// Reading, checking or importing the file failed.
class ProductImportFailure extends ProductImportState {
  final String errorMessage;

  /// Trying again can help (e.g. the store data could not be loaded). False
  /// when the file itself is the problem: the admin chooses another one.
  /// After a failed import, trying again checks the file again, so the new
  /// preview shows what is still left to import.
  final bool canRetry;

  ProductImportFailure({
    required this.errorMessage,
    this.canRetry = false,
  });
}
