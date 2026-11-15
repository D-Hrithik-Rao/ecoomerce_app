import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_import_cubit.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_import_state.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/erp_samples.dart';
import '../../support/fake_import.dart';
import '../../support/fake_repositories.dart';

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeImport fakes;
  late ProductImportCubit cubit;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    fakes = setUpFakeImport(read: Right(ErpSamples.table));
    cubit = ProductImportCubit();
  });

  tearDown(() => cubit.close());

  ProductImportMappingStep mappingState() => cubit.state as ProductImportMappingStep;

  /// Matches every value the suggestions leave open, and gives the test
  /// item (no gender or category in the file) defaults.
  void completeMapping() {
    var mapping = mappingState().mapping
      .withGenderValue('uniform', ProductGender.kids)
      .withSource(ProductImportField.gender, const ImportFieldSource(column: 'LEVEL1', value: '3'))
      .withSource(ProductImportField.category, const ImportFieldSource(column: 'LEVEL2', value: 'bags'));
    cubit.updateMapping(mapping);
  }

  test('a file that is not the template asks to match its columns, with suggestions', () async {
    await cubit.chooseFile();
    var state = mappingState();
    expect(state.fileName, ImportSamples.fileName);
    expect(state.table.headerRowNumber, 3);
    expect(state.mapping.source(ProductImportField.sku).column, 'ITEM CODE');
    expect(state.mapping.source(ProductImportField.sizes).column, 'PACK NAME');
    expect(state.mapping.groupBy, 'ITEM NAME W/O SHADE');
    expect(state.productCount, 8);
    expect(state.problems, ['Choose a gender for UNIFORM, or a gender for every other value.']);
    expect(state.canContinue, isFalse);
    expect(state.fromSaved, isFalse);
    expect(fakes.mappings.loads, 1);
    // Nothing is planned yet.
    expect(fakes.planner.calls, isEmpty);
    expect(await cubit.applyMapping(), 'Choose a gender for UNIFORM, or a gender for every other value.');
  });

  test('the template still goes straight to the preview', () async {
    fakes.codec.readResult = Right(ImportSamples.table);
    await cubit.chooseFile();
    expect(cubit.state, isA<ProductImportPreview>());
    expect((cubit.state as ProductImportPreview).mapping, isNull);
    expect(fakes.mappings.loads, 0);
  });

  test('matching the open values allows the preview, planned with the mapping', () async {
    await cubit.chooseFile();
    completeMapping();
    expect(mappingState().problems, isEmpty);
    expect(await cubit.applyMapping(), isNull);
    var preview = cubit.state as ProductImportPreview;
    expect(preview.mapping, isNotNull);
    expect(preview.plan.isMapped, isTrue);
    expect(preview.plan.rows, hasLength(8));
    expect(preview.plan.invalidCount, 0);
    // LEVEL3 (after the category's LEVEL2) is suggested as the subcategory.
    expect(preview.plan.newCategories.map((c) => c.title),
      ['Kurta Sets', 'Frocks', 'School', 'Demo School', 'Socks', 'T Shirts', 'Night Suit', 'Baba Suit']);
    expect(preview.plan.newCategories.where((c) => c.isSubcategory).single.parentId, '+new:School');
    expect(fakes.planner.calls.single.mapping, same(preview.mapping));

    // Switching updates off plans again with the same mapping.
    await cubit.setUpdateExisting(false);
    expect(fakes.planner.calls.last.mapping, same(preview.mapping));

    // Back to the matching, unchanged.
    cubit.editMapping();
    expect(mappingState().mapping, same(preview.mapping));
  });

  test('choosing another header row reads the columns again', () async {
    await cubit.chooseFile();
    cubit.setHeaderRow(2);
    var state = mappingState();
    expect(state.table.headerRowNumber, 2);
    expect(state.table.headers.first, ErpSamples.title);
    expect(state.mapping.source(ProductImportField.sku).column, '');
    expect(state.problems, isNotEmpty);
    cubit.setHeaderRow(3);
    expect(mappingState().table.headers, ErpSamples.headers);
    expect(mappingState().mapping.source(ProductImportField.sku).column, 'ITEM CODE');
  });

  test('a new gender column gets its values matched; no gender column needs a value', () async {
    await cubit.chooseFile();
    cubit.setMappingColumn(ProductImportField.gender, '');
    expect(mappingState().problems, contains('Choose a column or a value for Gender.'));
    cubit.setMappingColumn(ProductImportField.gender, 'LEVEL1');
    expect(mappingState().mapping.genderValues['boys'], ProductGender.boys);
  });

  test('importing creates the new categories first, then saves the matching for next time', () async {
    await cubit.chooseFile();
    completeMapping();
    await cubit.applyMapping();
    await cubit.startImport();
    await flush();

    var finished = cubit.state as ProductImportFinished;
    expect(finished.mappingSaveError, isNull);
    // Categories first, then the subcategory under its new category.
    expect(fakes.repository.createdCategories.map((c) => c.title),
      ['Kurta Sets', 'Frocks', 'School', 'Socks', 'T Shirts', 'Night Suit', 'Baba Suit', 'Demo School']);
    expect(fakes.repository.createdCategories.last.parentId, 'school');
    expect(finished.result.createdCategories.values.map((c) => c.categoryId), contains('kurta-sets'));
    var imported = fakes.repository.importedRows.single;
    expect(imported, hasLength(8));
    expect(imported.every((row) => !ProductImportCategories.isNew(row.draft!.categoryId)), isTrue);
    expect(imported.first.draft!.categoryId, 'kurta-sets');

    var saved = fakes.mappings.saves.single;
    expect(saved.categoryValues['kurta sets'], 'kurta-sets');
    expect(saved.genderValues['uniform'], ProductGender.kids);
    expect(saved.headerRow, 3);
  });

  test('the next file with the same columns goes straight to the preview', () async {
    fakes.mappings.saved = ErpSamples.mapping.withCategoryValue('frocks', 'women').withCategoryValue('school', 'men');
    await cubit.chooseFile();
    var preview = cubit.state as ProductImportPreview;
    expect(preview.usedSavedMapping, isTrue);
    expect(preview.plan.rows, hasLength(8));
    expect(preview.mapping!.genderValues['uniform'], ProductGender.kids);
  });

  test('a saved matching that misses a new value asks again, starting from it', () async {
    fakes.mappings.saved = ErpSamples.mapping.withGenderValue('uniform', null)
      .withSource(ProductImportField.gender, const ImportFieldSource(column: 'LEVEL1'));
    await cubit.chooseFile();
    var state = mappingState();
    expect(state.fromSaved, isTrue);
    expect(state.problems, ['Choose a gender for UNIFORM, or a gender for every other value.']);
  });

  test('a saved matching that can not be loaded is reported, and the columns are suggested', () async {
    fakes.mappings.loadError = 'Permission denied.';
    await cubit.chooseFile();
    expect(mappingState().savedMappingError, 'Permission denied.');
    expect(mappingState().mapping.source(ProductImportField.price).column, 'MRP');
  });

  test('a category that can not be created stops the import before any product is written', () async {
    await cubit.chooseFile();
    completeMapping();
    await cubit.applyMapping();
    fakes.repository.categoryError = 'Permission denied.';
    await cubit.startImport();
    var failure = cubit.state as ProductImportFailure;
    expect(failure.errorMessage, startsWith('The category "Kurta Sets" could not be created'));
    expect(failure.canRetry, isTrue);
    expect(fakes.repository.importedRows, isEmpty);
    expect(fakes.mappings.saves, isEmpty);

    // Trying again checks the file with the same matching.
    fakes.repository.categoryError = null;
    await cubit.retry();
    expect(cubit.state, isA<ProductImportPreview>());
    expect((cubit.state as ProductImportPreview).mapping, isNotNull);
  });

  test('a matching that can not be saved does not fail the import', () async {
    fakes.mappings.saveError = 'Permission denied.';
    await cubit.chooseFile();
    completeMapping();
    await cubit.applyMapping();
    await cubit.startImport();
    var finished = cubit.state as ProductImportFinished;
    expect(finished.result.created, 8);
    expect(finished.mappingSaveError, 'Permission denied.');
  });
}
