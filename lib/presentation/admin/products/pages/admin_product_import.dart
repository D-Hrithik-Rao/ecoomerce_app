import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/product_import_cubit.dart';
import '../bloc/product_import_state.dart';
import '../helpers/admin_spreadsheet_files.dart';
import '../helpers/import_display.dart';
import '../widgets/admin_form_theme.dart';
import '../widgets/import/import_mapping_view.dart';
import '../widgets/import/import_preview_view.dart';
import '../widgets/import/import_progress_view.dart';
import '../widgets/import/import_result_view.dart';
import '../widgets/import/import_row_details.dart';
import '../widgets/import/import_start_view.dart';

/// Bulk product upload from an Excel (.xlsx) or CSV file: download the
/// template, choose a file, review the preview, import. Pops `true` when
/// products were created or updated (also on system back), so the list that
/// opened it can refresh.
///
/// Like the product editor, open it from the admin shell (inside
/// `BlocProvider.value(value: context.read<AdminNavCubit>(), ...)`).
class AdminProductImportPage extends StatelessWidget {
  /// File dialogs; when null, the one registered with `sl` or the platform
  /// pickers (see ProductImportCubit).
  final AdminSpreadsheetFiles ? files;

  const AdminProductImportPage({this.files, super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ProductImportCubit(files: files),
      child: const _ProductImportView(),
    );
  }
}

class _ProductImportView extends StatefulWidget {
  const _ProductImportView();

  @override
  State<_ProductImportView> createState() => _ProductImportViewState();
}

class _ProductImportViewState extends State<_ProductImportView> {
  ImportRowFilter _filter = ImportRowFilter.all;

  ProductImportCubit get _cubit => context.read<ProductImportCubit>();

  // ------------------------------------------------------------ Actions

  Future<void> _downloadTemplate() async {
    var result = await _cubit.downloadTemplate();
    if (!mounted || result == null) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (message) => showAdminMessage(context, message),
    );
  }

  Future<void> _chooseFile() async {
    var error = await _cubit.chooseFile();
    if (!mounted || error == null) return;
    showAdminMessage(context, error, isError: true);
  }

  Future<void> _importAnother() async {
    _cubit.reset();
    await _chooseFile();
  }

  Future<void> _applyMapping() async {
    var problem = await _cubit.applyMapping();
    if (!mounted || problem == null) return;
    showAdminMessage(context, problem, isError: true);
  }

  Future<void> _setUpdateExisting(bool value) async {
    var error = await _cubit.setUpdateExisting(value);
    if (!mounted || error == null) return;
    showAdminMessage(context, error, isError: true);
  }

  Future<void> _confirmImport() async {
    var state = _cubit.state;
    if (state is! ProductImportPreview || !state.plan.canImport) return;
    var confirmed = await showConfirmDialog(
      context,
      title: 'Import products?',
      message: _confirmMessage(state.plan),
      confirmLabel: 'Import',
    );
    if (!confirmed || !mounted) return;
    await _cubit.startImport();
  }

  String _confirmMessage(ProductImportPlan plan) {
    var creates = plan.importableRows.where((row) => row.action == ProductImportAction.create).length;
    var updates = plan.importableRows.length - creates;
    var duplicates = plan.importableRows.where(importRowMayDuplicate).length;
    var parts = [
      if (creates > 0)
        '${AdminFormat.plural(creates, 'new product')} will be created',
      if (updates > 0)
        '${AdminFormat.plural(updates, 'existing product')} will be updated',
    ];
    var buffer = StringBuffer('${parts.join(' and ')}.');
    var newSubcategories = plan.newCategories.where((category) => category.isSubcategory).length;
    var newCategories = plan.newCategories.length - newSubcategories;
    if (newCategories > 0) {
      buffer.write(' ${AdminFormat.plural(newCategories, 'new category', 'new categories')} '
        '${newCategories == 1 ? 'is' : 'are'} created first.');
    }
    if (newSubcategories > 0) {
      buffer.write(' ${AdminFormat.plural(newSubcategories, 'new subcategory', 'new subcategories')} '
        '${newSubcategories == 1 ? 'is' : 'are'} created first.');
    }
    if (duplicates > 0) {
      buffer.write(duplicates == 1
        ? ' 1 new product may duplicate a product you already have.'
        : ' $duplicates new products may duplicate products you already have.');
    }
    if (plan.invalidCount > 0) {
      buffer.write(' ${importRowCount(plan.invalidCount)} with errors will be skipped.');
    }
    buffer.write('\n\nKeep this screen open until the import finishes.');
    return buffer.toString();
  }

  void _openRow(ProductImportRow row) {
    var state = _cubit.state;
    if (state is! ProductImportPreview) return;
    showImportRowDetails(context, row: row, table: state.table, storeData: state.storeData);
  }

  void _done() => Navigator.of(context).pop(_cubit.wroteProducts);

  void _onPopInvoked(bool didPop, Object ? result) {
    if (didPop) return;
    if (_cubit.state is ProductImportImporting) {
      showAdminMessage(context, 'The import is still running. Keep this screen open until it finishes.');
      return;
    }
    Navigator.of(context).pop(_cubit.wroteProducts);
  }

  // -------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ProductImportCubit, ProductImportState>(
      // A new file starts with every row shown; a file that could not be
      // opened brings back the same preview.
      listenWhen: (previous, current) => current is ProductImportPreview &&
        previous is! ProductImportPreview && previous is! ProductImportOpening,
      listener: (context, state) => setState(() => _filter = ImportRowFilter.all),
      builder: (context, state) {
        var importing = state is ProductImportImporting;
        return PopScope(
          canPop: !importing && !_cubit.wroteProducts,
          onPopInvokedWithResult: _onPopInvoked,
          child: Scaffold(
            appBar: const AdminAppBar(
              title: 'Bulk upload',
              showAccountMenu: false,
            ),
            body: AdminFormTheme(child: _body(state)),
            bottomNavigationBar: _bottomBar(state),
          ),
        );
      },
    );
  }

  Widget _body(ProductImportState state) {
    var palette = context.palette;
    if (state is ProductImportOpening) {
      return const ImportProgressView(
        title: 'Opening the file…',
        message: 'A file stored in Google Drive or another cloud app can take a moment to download.',
      );
    }
    if (state is ProductImportReading) {
      return ImportProgressView(
        title: state.checking
          ? 'Checking ${importRowCount(state.rowCount ?? 0)}…'
          : 'Reading ${state.fileName}…',
        message: state.checking
          ? 'Matching SKUs and categories with your catalog. Nothing is saved yet.'
          : null,
      );
    }
    if (state is ProductImportMappingStep) {
      return ImportMappingView(
        state: state,
        onMappingChanged: _cubit.updateMapping,
        onColumnChanged: _cubit.setMappingColumn,
        onHeaderRowChanged: _cubit.setHeaderRow,
        onChooseAnotherFile: _chooseFile,
      );
    }
    if (state is ProductImportPreview) {
      return ImportPreviewView(
        state: state,
        filter: _filter,
        onFilterChanged: (filter) => setState(() => _filter = filter),
        onUpdateExistingChanged: _setUpdateExisting,
        onChooseAnotherFile: _chooseFile,
        onOpenRow: _openRow,
        onEditMapping: state.mapping == null ? null : _cubit.editMapping,
      );
    }
    if (state is ProductImportImporting) {
      // Progress is reported after each saved batch of rows. Until the first
      // one the bar moves without a count, so a small file does not look
      // stuck at "0 of 30 rows".
      var started = state.done > 0;
      return ImportProgressView(
        title: 'Importing products…',
        progressBar: true,
        progress: started ? state.progress : null,
        progressLabel: started
          ? '${state.done} of ${importRowCount(state.total)} done'
          : 'Saving ${importRowCount(state.total)}…',
        footer: AdminNotice(
          icon: Icons.info_outline_rounded,
          color: palette.info,
          message: 'Keep this screen open until the import finishes.',
        ),
      );
    }
    if (state is ProductImportFinished) {
      return ImportResultView(state: state);
    }
    if (state is ProductImportFailure) {
      return AdminErrorView(
        message: state.errorMessage,
        onRetry: state.canRetry ? _cubit.retry : null,
        action: state.canRetry
          ? TextButton.icon(
              onPressed: _chooseFile,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('Choose another file'),
            )
          : FilledButton.icon(
              onPressed: _chooseFile,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Choose another file'),
            ),
      );
    }
    var start = state is ProductImportStart ? state : ProductImportStart();
    return ImportStartView(
      preparingTemplate: start.preparingTemplate,
      onDownloadTemplate: _downloadTemplate,
      onChooseFile: _chooseFile,
    );
  }

  Widget ? _bottomBar(ProductImportState state) {
    if (state is ProductImportMappingStep) return _mappingBar(state);
    if (state is ProductImportPreview) return _previewBar(state.plan);
    if (state is ProductImportFinished) return _resultBar();
    return null;
  }

  Widget _mappingBar(ProductImportMappingStep state) {
    var palette = context.palette;
    var count = state.productCount;
    return _BottomBar(
      maxWidth: importMappingMaxWidth,
      children: [
        if (state.problems.isNotEmpty) ...[
          Text(
            state.problems.length == 1
              ? 'One choice is still missing (see above).'
              : '${state.problems.length} choices are still missing (see above).',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            onPressed: state.canContinue ? _applyMapping : null,
            icon: state.planning ? const AdminSpinner(color: Colors.white) : const Icon(Icons.preview_outlined),
            label: Text(state.planning
              ? 'Checking ${AdminFormat.plural(count, 'product')}…'
              : 'Preview ${AdminFormat.plural(count, 'product')}'),
          ),
        ),
      ],
    );
  }

  Widget _previewBar(ProductImportPlan plan) {
    var palette = context.palette;
    var count = plan.importableRows.length;
    // With file errors the banner above the rows says what to do.
    String ? note;
    if (plan.fileErrors.isEmpty && plan.invalidCount > 0) {
      note = '${importRowCount(plan.invalidCount)} with errors will be skipped.';
    } else if (plan.fileErrors.isEmpty && count == 0 && plan.rows.isNotEmpty) {
      // Often a file whose empty cells were meant to clear a value.
      note = 'Every row matches your catalog. Empty cells keep the current values: to change a value, '
        'type the new one (e.g. No or 0).';
    }
    return _BottomBar(
      maxWidth: importPreviewMaxWidth,
      children: [
        if (note != null) ...[
          Text(
            note,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            onPressed: plan.canImport ? _confirmImport : null,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(count > 0 ? 'Import ${AdminFormat.plural(count, 'product')}' : 'Nothing to import'),
          ),
        ),
      ],
    );
  }

  Widget _resultBar() {
    var done = FilledButton.icon(
      onPressed: _done,
      icon: const Icon(Icons.check_rounded),
      label: const Text('Done'),
    );
    var another = OutlinedButton.icon(
      onPressed: _importAnother,
      icon: const Icon(Icons.upload_file_rounded),
      label: const Text('Import another file'),
    );
    return _BottomBar(
      maxWidth: 760,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 440) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 50, child: done),
                  const SizedBox(height: 8),
                  // At least 48 dp, the smallest tap target on Android.
                  SizedBox(height: 48, child: another),
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SizedBox(height: 48, child: another),
                const SizedBox(width: 12),
                SizedBox(height: 48, child: done),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Bar at the bottom of the screen, styled like the product editor's save bar.
class _BottomBar extends StatelessWidget {
  final double maxWidth;
  final List<Widget> children;

  const _BottomBar({required this.maxWidth, required this.children});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Material(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
