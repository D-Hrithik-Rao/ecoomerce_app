import 'dart:async';

import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_import_cubit.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_import_state.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_catalog_sync.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';

/// Lets the cubit's stream deliver the states emitted so far.
Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeImport fakes;
  late ProductImportCubit cubit;
  late List<ProductImportState> states;
  late StreamSubscription<ProductImportState> subscription;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    fakes = setUpFakeImport();
    cubit = ProductImportCubit();
    states = [];
    subscription = cubit.stream.listen(states.add);
  });

  tearDown(() async {
    await subscription.cancel();
    await cubit.close();
  });

  test('uses the file dialogs registered with the service locator', () {
    expect(cubit.files, same(fakes.files));
  });

  test('choosing a file reads it, checks it and shows the preview', () async {
    expect(await cubit.chooseFile(), isNull);
    await flush();

    expect(states[0], isA<ProductImportReading>()
      .having((s) => s.fileName, 'fileName', ImportSamples.fileName)
      .having((s) => s.checking, 'checking', isFalse));
    expect(states[1], isA<ProductImportReading>()
      .having((s) => s.checking, 'checking', isTrue)
      .having((s) => s.rowCount, 'rowCount', 7));
    var preview = cubit.state as ProductImportPreview;
    expect(preview.fileName, ImportSamples.fileName);
    expect(preview.plan.updateExisting, isTrue);
    expect(preview.table, same(fakes.codec.readResult.getOrElse(() => throw StateError('no table'))));
  });

  test('a cancelled pick changes nothing', () async {
    fakes.files.pick = null;
    expect(await cubit.chooseFile(), isNull);
    await flush();
    expect(states, isEmpty);
    expect(cubit.state, isA<ProductImportStart>());
  });

  test('a chosen file that is still being opened shows it, and another tap does not pick again', () async {
    fakes.files.opening = Completer<void>();
    var choosing = cubit.chooseFile();
    await flush();
    expect(cubit.state, isA<ProductImportOpening>());
    expect(cubit.isBusy, isTrue);

    expect(await cubit.chooseFile(), isNull);
    expect(fakes.files.picks, 1);

    fakes.files.opening!.complete();
    expect(await choosing, isNull);
    expect(cubit.state, isA<ProductImportPreview>());
    expect(fakes.files.picks, 1);
  });

  test('a second tap while the file window is open does not open another one', () async {
    fakes.files.windowOpen = Completer<void>();
    var first = cubit.chooseFile();
    await flush();
    expect(cubit.state, isA<ProductImportStart>());

    // E.g. a double tap on "Choose file".
    expect(await cubit.chooseFile(), isNull);
    expect(fakes.files.picks, 1);

    fakes.files.windowOpen!.complete();
    await first;
    expect(cubit.state, isA<ProductImportPreview>());
  });

  test('a chosen file that cannot be opened brings back the screen it was chosen on', () async {
    await cubit.chooseFile();
    var preview = cubit.state as ProductImportPreview;

    const message = 'Could not open the selected file. If it is in Google Drive or another cloud app, '
      'download it to your phone first, then try again.';
    fakes.files.opening = Completer<void>();
    fakes.files.pick = const Left(message);
    var choosing = cubit.chooseFile();
    await flush();
    expect(cubit.state, isA<ProductImportOpening>());

    fakes.files.opening!.complete();
    expect(await choosing, message);
    expect(cubit.state, same(preview));
  });

  test('switching updates off plans again from the rows already read', () async {
    await cubit.chooseFile();
    var table = (cubit.state as ProductImportPreview).table;

    expect(await cubit.setUpdateExisting(false), isNull);
    var preview = cubit.state as ProductImportPreview;
    expect(preview.plan.updateExisting, isFalse);
    expect(preview.table, same(table));
    expect(fakes.codec.reads, hasLength(1));
    expect(fakes.planner.calls.map((c) => c.updateExisting), [true, false]);

    // The choice is kept for the next file.
    await cubit.chooseFile();
    expect((cubit.state as ProductImportPreview).plan.updateExisting, isFalse);
  });

  test('importing reports progress, then the result, and lets the lists refresh', () async {
    var revision = AdminCatalogSync.products.value;
    await cubit.chooseFile();
    await flush();
    states.clear();

    await cubit.startImport();
    await flush();

    var progress = states.whereType<ProductImportImporting>().map((s) => '${s.done}/${s.total}').toList();
    expect(progress, ['0/4', '2/4', '4/4']);
    var finished = cubit.state as ProductImportFinished;
    expect(finished.result.created, 3);
    expect(finished.result.updated, 1);
    expect(cubit.wroteProducts, isTrue);
    expect(AdminCatalogSync.products.value, revision + 1);
  });

  test('an import where every row fails does not report a change', () async {
    fakes.repository.failures = {for (var row in [2, 3, 7, 8]) row: 'Not saved.'};
    var revision = AdminCatalogSync.products.value;
    await cubit.chooseFile();
    await cubit.startImport();

    var finished = cubit.state as ProductImportFinished;
    expect(finished.result.failed, 4);
    expect(cubit.wroteProducts, isFalse);
    expect(AdminCatalogSync.products.value, revision);
  });

  test('nothing else starts while an import runs', () async {
    fakes.repository.hold = Completer<void>();
    await cubit.chooseFile();
    var running = cubit.startImport();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.isBusy, isTrue);
    expect(await cubit.chooseFile(), isNull);
    expect(fakes.files.picks, 1);
    cubit.reset();
    expect(cubit.state, isA<ProductImportImporting>());

    fakes.repository.hold!.complete();
    await running;
    expect(cubit.state, isA<ProductImportFinished>());
  });

  test('a file the codec cannot read fails without a retry', () async {
    fakes.codec.readResult = const Left('This file is not a valid Excel workbook.');
    await cubit.chooseFile();

    var failure = cubit.state as ProductImportFailure;
    expect(failure.errorMessage, 'This file is not a valid Excel workbook.');
    expect(failure.canRetry, isFalse);
  });

  test('a failed import can be retried by checking the file again', () async {
    fakes.repository.importError = 'Your session has expired. Sign in again to import products.';
    await cubit.chooseFile();
    await cubit.startImport();
    expect(cubit.state, isA<ProductImportFailure>().having((s) => s.canRetry, 'canRetry', isTrue));
    expect(cubit.wroteProducts, isFalse);

    fakes.repository.importError = null;
    await cubit.retry();
    expect(cubit.state, isA<ProductImportPreview>());
    expect(fakes.codec.reads, hasLength(1));
  });

  test('the template is built and saved under the template name', () async {
    var message = await cubit.downloadTemplate();
    await flush();

    expect(message, const Right<String, String>('Template saved. Add one row per product, then choose the file in step 2.'));
    expect(states.map((s) => (s as ProductImportStart).preparingTemplate), [true, false]);
    expect(fakes.files.saves.single.$1, 'babli-products-template.xlsx');
  });

  test('a cancelled template save returns no message', () async {
    fakes.files.saveResult = const Right(false);
    expect(await cubit.downloadTemplate(), isNull);
    expect(cubit.state, isA<ProductImportStart>().having((s) => s.preparingTemplate, 'preparing', isFalse));
  });

  test('a template that cannot be saved returns the reason', () async {
    fakes.files.saveResult = const Left('Could not save the file. The disk is full.');
    expect(await cubit.downloadTemplate(), const Left<String, String>('Could not save the file. The disk is full.'));
  });

  test('rows with errors are not imported', () async {
    await cubit.chooseFile();
    var plan = (cubit.state as ProductImportPreview).plan;
    expect(plan.importableRows.map((row) => row.action).toSet(),
      {ProductImportAction.create, ProductImportAction.update});
    await cubit.startImport();
    expect(fakes.repository.importedRows.single.map((row) => row.rowNumber), [2, 3, 7, 8]);
  });
}
