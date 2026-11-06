import 'package:babli_fashion/domain/admin/bulk/product_import.dart';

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

/// What importing the file will do, row by row. Nothing is saved yet.
class ProductImportPreview extends ProductImportState {
  final String fileName;

  /// The file's rows, kept so the preview can be rebuilt (e.g. when
  /// "Update existing products" is switched) without reading it again.
  final SpreadsheetTable table;

  /// Store categories and products the plan was made with.
  final ProductImportContext storeData;
  final ProductImportPlan plan;

  ProductImportPreview({
    required this.fileName,
    required this.table,
    required this.storeData,
    required this.plan,
  });

  ProductImportPreview copyWith({ProductImportPlan ? plan}) {
    return ProductImportPreview(
      fileName: fileName,
      table: table,
      storeData: storeData,
      plan: plan ?? this.plan,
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

  ProductImportFinished({
    required this.plan,
    required this.result,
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
