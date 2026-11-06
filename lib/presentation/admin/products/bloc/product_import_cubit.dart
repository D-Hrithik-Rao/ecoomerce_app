import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../helpers/admin_catalog_sync.dart';
import '../helpers/admin_spreadsheet_files.dart';
import 'product_import_state.dart';

/// Bulk product upload: template download, reading and checking a file, the
/// preview and the import. Methods for actions that keep the current screen
/// return the message to show.
class ProductImportCubit extends Cubit<ProductImportState> {
  final AdminSpreadsheetFiles files;

  /// Uses [files], else an [AdminSpreadsheetFiles] registered with `sl`
  /// (tests register a fake), else the platform file dialogs.
  ProductImportCubit({AdminSpreadsheetFiles ? files})
    : files = files ?? (sl.isRegistered<AdminSpreadsheetFiles>()
        ? sl<AdminSpreadsheetFiles>()
        : const FilePickerSpreadsheetFiles()),
      super(ProductImportStart());

  bool _wroteProducts = false;

  /// The "Update existing products" switch; the admin's choice is kept for
  /// the next file.
  bool _updateExisting = true;

  /// What "Try again" does on the failure screen.
  Future<void> Function() ? _retry;

  /// The file window is open or the chosen file is still being opened, so a
  /// second "Choose file" tap does not open another window.
  bool _picking = false;

  /// Products were created or updated since the page opened, so the screen
  /// that opened it should refresh.
  bool get wroteProducts => _wroteProducts;

  /// A file is being opened, read, checked or imported.
  bool get isBusy =>
    state is ProductImportOpening || state is ProductImportReading || state is ProductImportImporting;

  // ------------------------------------------------------------ Template

  /// Builds the template and asks where to save it. Returns null when the
  /// admin cancelled the save dialog, otherwise the message to show.
  Future<Either<String, String>?> downloadTemplate() async {
    var current = state;
    if (current is! ProductImportStart || current.preparingTemplate) return null;
    emit(ProductImportStart(preparingTemplate: true));
    Either<String, String> ? message;
    try {
      var template = await sl<BuildProductImportTemplateUseCase>().call();
      message = await template.fold<Future<Either<String, String>?>>(
        (error) async => Left(error),
        (bytes) async {
          var saved = await files.saveFile(fileName: ProductSpreadsheetCodec.templateFileName, bytes: bytes);
          return saved.fold<Either<String, String>?>(
            (error) => Left(error),
            (done) => done
              ? const Right('Template saved. Add one row per product, then choose the file in step 2.')
              : null,
          );
        },
      );
    } catch (e) {
      message = Left('Could not create the template: $e');
    }
    if (isClosed) return message;
    if (state is ProductImportStart) emit(ProductImportStart());
    return message;
  }

  // ---------------------------------------------------- Reading and checking

  /// Lets the admin choose a file, then reads and checks it. While the device
  /// is still opening the chosen file the state is [ProductImportOpening].
  /// Returns the message to show when the file could not be opened; null
  /// otherwise (also when the admin cancelled).
  Future<String?> chooseFile() async {
    var current = state;
    if (_picking || isBusy || (current is ProductImportStart && current.preparingTemplate)) return null;
    _picking = true;
    Either<String, SpreadsheetFile> ? picked;
    try {
      picked = await files.pickSpreadsheet(
        onOpening: () {
          if (_picking && !isClosed && identical(state, current)) emit(ProductImportOpening());
        },
      );
    } catch (e) {
      picked = Left('Could not open the file: $e');
    } finally {
      _picking = false;
    }
    if (isClosed) return null;
    var opening = state is ProductImportOpening;
    var file = picked?.fold<SpreadsheetFile?>((_) => null, (file) => file);
    if (file == null) {
      // Cancelled or failed: back to the screen the file was chosen on.
      if (opening) emit(current);
      return picked?.fold<String?>((error) => error, (_) => null);
    }
    if (isBusy && !opening) return null;
    await _read(file);
    return null;
  }

  /// Back to the start screen.
  void reset() {
    if (isBusy) return;
    _retry = null;
    emit(ProductImportStart());
  }

  /// Repeats the step that failed (see [ProductImportFailure.canRetry]).
  Future<void> retry() async {
    var action = _retry;
    if (action == null || state is! ProductImportFailure) return;
    await action();
  }

  Future<void> _read(SpreadsheetFile file) async {
    _retry = null;
    emit(ProductImportReading(fileName: file.fileName));
    Either<String, SpreadsheetTable> read;
    try {
      read = await sl<ReadProductSpreadsheetUseCase>().call(params: file);
    } catch (e) {
      read = Left('Could not read ${file.fileName}: $e');
    }
    if (isClosed) return;
    await read.fold<Future<void>>(
      (error) async => _fail(error),
      (table) => _check(file.fileName, table),
    );
  }

  /// Loads the store's categories and products, then plans the import of
  /// [table] for the preview.
  Future<void> _check(String fileName, SpreadsheetTable table) async {
    _retry = null;
    emit(ProductImportReading(fileName: fileName, checking: true, rowCount: table.rows.length));
    Either<String, ProductImportContext> loaded;
    try {
      loaded = await sl<LoadProductImportContextUseCase>().call();
    } catch (e) {
      loaded = Left('Could not load your products and categories: $e');
    }
    if (isClosed) return;
    var storeData = loaded.fold<ProductImportContext?>((_) => null, (data) => data);
    if (storeData == null) {
      _fail(
        loaded.fold((error) => error, (_) => 'Could not load your products and categories.'),
        retry: () => _check(fileName, table),
      );
      return;
    }

    ProductImportPlan plan;
    try {
      plan = await sl<PlanProductImportUseCase>().call(
        params: PlanProductImportParams(
          table: table,
          fileName: fileName,
          context: storeData,
          updateExisting: _updateExisting,
        ),
      );
    } catch (e) {
      if (!isClosed) _fail('Could not check the rows of $fileName: $e');
      return;
    }
    if (isClosed) return;
    emit(ProductImportPreview(fileName: fileName, table: table, storeData: storeData, plan: plan));
  }

  // -------------------------------------------------------------- Preview

  /// Rebuilds the preview from the rows already read, with or without
  /// updating existing products. Returns a message when that failed.
  Future<String?> setUpdateExisting(bool value) async {
    var current = state;
    if (current is! ProductImportPreview || current.plan.updateExisting == value) return null;
    ProductImportPlan plan;
    try {
      plan = await sl<PlanProductImportUseCase>().call(
        params: PlanProductImportParams(
          table: current.table,
          fileName: current.fileName,
          context: current.storeData,
          updateExisting: value,
        ),
      );
    } catch (e) {
      return 'Could not update the preview: $e';
    }
    if (isClosed) return null;
    var latest = state;
    if (latest is ProductImportPreview && identical(latest.table, current.table)) {
      _updateExisting = value;
      emit(latest.copyWith(plan: plan));
    }
    return null;
  }

  // --------------------------------------------------------------- Import

  /// Saves the preview's new and updated products.
  Future<void> startImport() async {
    var current = state;
    if (current is! ProductImportPreview || !current.plan.canImport) return;
    var plan = current.plan;
    _retry = null;
    emit(ProductImportImporting(plan: plan, done: 0, total: plan.importableRows.length));

    Either<String, ProductImportResult> result;
    try {
      result = await sl<ImportProductsUseCase>().call(
        params: ImportProductsParams(
          plan: plan,
          onProgress: (done, total) => _showProgress(plan, done, total),
        ),
      );
    } catch (e) {
      // Rows saved before the error stay saved: refresh the lists, and check
      // the file again on retry so the preview shows what is left.
      _productsChanged();
      if (!isClosed) {
        _fail(
          'The import stopped unexpectedly, so some products may already be saved. ($e)\n\n'
            'Try again to check the file against your catalog: rows that were saved show as "No changes".',
          retry: () => _check(current.fileName, current.table),
        );
      }
      return;
    }

    var imported = result.fold<ProductImportResult?>((_) => null, (value) => value);
    if (imported != null && imported.created + imported.updated > 0) _productsChanged();
    if (isClosed) return;
    if (imported == null) {
      _fail(
        result.fold((error) => error, (_) => 'The import did not start.'),
        retry: () => _check(current.fileName, current.table),
      );
      return;
    }
    emit(ProductImportFinished(plan: plan, result: imported));
  }

  void _showProgress(ProductImportPlan plan, int done, int total) {
    if (isClosed) return;
    var latest = state;
    if (latest is ProductImportImporting && identical(latest.plan, plan)) {
      emit(ProductImportImporting(plan: plan, done: done, total: total));
    }
  }

  /// Lets the product lists and the overview refresh, like the product editor
  /// does after saving.
  void _productsChanged() {
    _wroteProducts = true;
    AdminCatalogSync.productsChanged();
  }

  void _fail(String message, {Future<void> Function() ? retry}) {
    _retry = retry;
    emit(ProductImportFailure(errorMessage: message, canRetry: retry != null));
  }
}
