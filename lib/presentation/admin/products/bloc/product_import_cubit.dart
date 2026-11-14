import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapper.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_suggestions.dart';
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
  bool get isBusy {
    var current = state;
    return current is ProductImportOpening || current is ProductImportReading || current is ProductImportImporting ||
      (current is ProductImportMappingStep && current.planning);
  }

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
  /// [table] for the preview. A file that is not the template goes to "Match
  /// your columns" first, unless the business's saved mapping fits it (same
  /// headers and every value matched), or [mapping] is given (trying again).
  Future<void> _check(String fileName, SpreadsheetTable table, {ProductImportMapping ? mapping}) async {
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
        retry: () => _check(fileName, table, mapping: mapping),
      );
      return;
    }

    if (mapping == null && !ProductImportColumns.matchesTemplate(table.headers)) {
      await _startMapping(fileName, table, storeData);
      return;
    }
    await _preview(fileName, table, storeData, mapping: mapping);
  }

  /// Plans [table] (with [mapping] for a file that is not the template) and
  /// shows the preview.
  Future<void> _preview(
    String fileName,
    SpreadsheetTable table,
    ProductImportContext storeData, {
    ProductImportMapping ? mapping,
    bool usedSavedMapping = false,
  }) async {
    ProductImportPlan plan;
    try {
      plan = await sl<PlanProductImportUseCase>().call(
        params: PlanProductImportParams(
          table: table,
          fileName: fileName,
          context: storeData,
          updateExisting: _updateExisting,
          mapping: mapping,
        ),
      );
    } catch (e) {
      if (!isClosed) _fail('Could not check the rows of $fileName: $e');
      return;
    }
    if (isClosed) return;
    emit(ProductImportPreview(
      fileName: fileName,
      table: table,
      storeData: storeData,
      plan: plan,
      mapping: mapping,
      usedSavedMapping: usedSavedMapping,
    ));
  }

  // ------------------------------------------------------ Column matching

  /// The business's saved mapping, then either the preview (it fits this
  /// file) or "Match your columns" with suggestions.
  Future<void> _startMapping(String fileName, SpreadsheetTable table, ProductImportContext storeData) async {
    Either<String, ProductImportMapping ?> loaded;
    try {
      loaded = await sl<GetProductImportMappingUseCase>().call();
    } catch (e) {
      loaded = Left('$e');
    }
    if (isClosed) return;
    var saved = loaded.fold<ProductImportMapping?>((_) => null, (mapping) => mapping);
    var loadError = loaded.fold<String?>((error) => error, (_) => null);
    _savedMapping = saved;

    if (saved != null) {
      var savedTable = table.withHeaderRow(saved.headerRow) ?? table;
      if (saved.matchesLayout(savedTable)) {
        var mapping = ProductImportSuggestions.suggest(savedTable, storeData.categories, saved: saved);
        if (ProductImportMapper.problems(savedTable, mapping, storeData.categories).isEmpty) {
          await _preview(fileName, savedTable, storeData, mapping: mapping, usedSavedMapping: true);
          return;
        }
        _emitMapping(fileName, savedTable, storeData, mapping, fromSaved: true);
        return;
      }
    }
    var mapping = ProductImportSuggestions.suggest(table, storeData.categories, saved: saved);
    _emitMapping(fileName, table, storeData, mapping, fromSaved: saved != null, savedMappingError: loadError);
  }

  void _emitMapping(
    String fileName,
    SpreadsheetTable table,
    ProductImportContext storeData,
    ProductImportMapping mapping, {
    bool fromSaved = false,
    String ? savedMappingError,
  }) {
    if (isClosed) return;
    emit(ProductImportMappingStep(
      fileName: fileName,
      table: table,
      storeData: storeData,
      mapping: mapping,
      problems: ProductImportMapper.problems(table, mapping, storeData.categories),
      productCount: ProductImportMapper.productCount(table, mapping),
      fromSaved: fromSaved,
      savedMappingError: savedMappingError,
    ));
  }

  /// The business's saved mapping as loaded for the current file.
  ProductImportMapping ? _savedMapping;

  /// Replaces the column matching (e.g. a value's gender or the grouping).
  void updateMapping(ProductImportMapping mapping) {
    var current = state;
    if (current is! ProductImportMappingStep || current.planning) return;
    _emitMapping(current.fileName, current.table, current.storeData, mapping,
      fromSaved: current.fromSaved, savedMappingError: current.savedMappingError);
  }

  /// Takes [field] from [column] ('' for none). A new gender or category
  /// column gets its values matched where possible.
  void setMappingColumn(ProductImportField field, String column) {
    var current = state;
    if (current is! ProductImportMappingStep || current.planning) return;
    var mapping = current.mapping.withSource(field, current.mapping.source(field).copyWith(column: column));
    if (field == ProductImportField.gender || field == ProductImportField.category) {
      mapping = ProductImportSuggestions.completeValues(mapping, current.table, current.storeData.categories);
    }
    updateMapping(mapping);
  }

  /// Reads the file again with row [rowNumber] as the header row, and
  /// suggests the columns again.
  void setHeaderRow(int rowNumber) {
    var current = state;
    if (current is! ProductImportMappingStep || current.planning || current.table.headerRowNumber == rowNumber) return;
    var table = current.table.withHeaderRow(rowNumber);
    if (table == null) return;
    var mapping = ProductImportSuggestions.suggest(table, current.storeData.categories, saved: _savedMapping);
    _emitMapping(current.fileName, table, current.storeData, mapping,
      fromSaved: current.fromSaved, savedMappingError: current.savedMappingError);
  }

  /// Makes the preview with the column matching. Returns what is still to be
  /// chosen when it can not be used yet.
  Future<String?> applyMapping() async {
    var current = state;
    if (current is! ProductImportMappingStep || current.planning) return null;
    if (current.problems.isNotEmpty) return current.problems.first;
    emit(current.copyWith(planning: true));
    await _preview(current.fileName, current.table, current.storeData, mapping: current.mapping);
    return null;
  }

  /// Back from the preview of a column-matched file to "Match your columns".
  void editMapping() {
    var current = state;
    if (current is! ProductImportPreview) return;
    var mapping = current.mapping;
    if (mapping == null) return;
    _emitMapping(current.fileName, current.table, current.storeData, mapping, fromSaved: current.usedSavedMapping);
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
          mapping: current.mapping,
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
          retry: () => _check(current.fileName, current.table, mapping: current.mapping),
        );
      }
      return;
    }

    var imported = result.fold<ProductImportResult?>((_) => null, (value) => value);
    if (imported != null && imported.created + imported.updated + imported.createdCategories.length > 0) {
      _productsChanged();
    }
    if (isClosed) return;
    if (imported == null) {
      _fail(
        result.fold((error) => error, (_) => 'The import did not start.'),
        retry: () => _check(current.fileName, current.table, mapping: current.mapping),
      );
      return;
    }
    var mappingError = await _saveMapping(current.mapping, imported);
    if (isClosed) return;
    emit(ProductImportFinished(plan: plan, result: imported, mappingSaveError: mappingError));
  }

  /// Saves the column matching of an imported file for the next one (the
  /// new categories replaced by the ones created). Returns why it could not
  /// be saved, or null (also for the template, which has none).
  Future<String ?> _saveMapping(ProductImportMapping ? mapping, ProductImportResult result) async {
    if (mapping == null) return null;
    var saved = mapping.withCreatedCategories(result.createdCategories);
    try {
      var outcome = await sl<SaveProductImportMappingUseCase>().call(params: saved);
      return outcome.fold((error) => error, (value) {
        _savedMapping = value;
        return null;
      });
    } catch (e) {
      return '$e';
    }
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
