import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapper.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_planner.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_suggestions.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';

// Subcategories: a category with a parentId (one level). Products keep the
// top-level category in categoryId and the subcategory in subcategoryId.

SpreadsheetTable tableOf(List<String> headers, List<List<String>> rows) => SpreadsheetTable(
  sheetName: 'Sheet1',
  headerRowNumber: 1,
  headers: headers,
  rows: [for (var i = 0; i < rows.length; i++) SpreadsheetRow(rowNumber: i + 2, cells: rows[i])],
);

final categories = [
  CategoryEntity(categoryId: 'uniform', title: 'Uniform', image: ''),
  CategoryEntity(categoryId: 'somaiya', title: 'Somaiya', image: '', parentId: 'uniform'),
  CategoryEntity(categoryId: 'shirts', title: 'Shirts', image: ''),
  // The same name under another category.
  CategoryEntity(categoryId: 'somaiya-2', title: 'Somaiya', image: '', parentId: 'shirts'),
];

ProductEntity product(String sku, {String categoryId = 'uniform', String subcategoryId = ''}) => ProductEntity(
  categoryId: categoryId,
  subcategoryId: subcategoryId,
  colors: [ProductColorEntity(title: 'Blue', rgb: [0, 0, 255])],
  createdDate: Timestamp.fromMillisecondsSinceEpoch(0),
  discountedPrice: 0,
  gender: 1,
  images: const [],
  price: 499,
  sizes: const ['S'],
  productId: 'id-$sku',
  salesNumber: 0,
  title: 'Product $sku',
  sku: sku,
);

const templateHeaders = ['SKU', 'Title', 'Category', 'Subcategory', 'Gender', 'Price', 'Sizes', 'Colors'];

ProductImportPlan planTemplate(List<List<String>> rows, {List<ProductEntity> products = const []}) {
  return ProductImportPlanner.plan(
    table: tableOf(templateHeaders, rows),
    fileName: 'products.csv',
    context: ProductImportContext(categories: categories, products: products),
    updateExisting: true,
    newProductId: () => 'new',
  );
}

ProductImportRow rowOf(ProductImportPlan plan, String sku) => plan.rows.firstWhere((row) => row.sku == sku);

/// Records the categories the import creates; ids are made from the title.
class _CategoryRecorder extends FakeAdminProductRepository {
  final List<CategoryDraft> createdCategories = [];

  @override
  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft) async {
    createdCategories.add(draft);
    var id = draft.title.toLowerCase().replaceAll(' ', '-');
    if (draft.parentId.isNotEmpty) id = '${draft.parentId}--$id';
    return Right(CategoryEntity(categoryId: id, title: draft.title, image: '', parentId: draft.parentId));
  }
}

void main() {
  group('CategoryTree', () {
    test('top level: categories without a parent, and subcategories whose parent is gone', () {
      var orphan = CategoryEntity(categoryId: 'old', title: 'Old', image: '', parentId: 'deleted');
      expect(CategoryTree.topLevel([...categories, orphan]).map((c) => c.categoryId), ['uniform', 'shirts', 'old']);
      expect(CategoryTree.childrenOf('uniform', categories).map((c) => c.categoryId), ['somaiya']);
      expect(CategoryTree.childrenOf('', categories), isEmpty);
      expect(CategoryTree.find('somaiya-2', categories)!.parentId, 'shirts');
    });
  });

  group('template file: Subcategory column', () {
    test('names a subcategory of the row\'s category, by title or id', () {
      var plan = planTemplate([
        ['A-1', 'Track Pant', 'Uniform', 'somaiya', 'Boys', '499', 'S', 'Blue'],
        ['A-2', 'Shirt', 'Shirts', 'SOMAIYA', 'Boys', '499', 'S', 'Blue'],
        ['A-3', 'Belt', 'Uniform', '', 'Boys', '199', 'Free', 'Black'],
      ]);
      expect(rowOf(plan, 'A-1').draft!.subcategoryId, 'somaiya');
      expect(rowOf(plan, 'A-2').draft!.categoryId, 'shirts');
      expect(rowOf(plan, 'A-2').draft!.subcategoryId, 'somaiya-2');
      expect(rowOf(plan, 'A-3').draft!.subcategoryId, '');
    });

    test('a Category cell never names a subcategory', () {
      var row = planTemplate([['A-4', 'Tie', 'Somaiya', '', 'Boys', '99', 'Free', 'Blue']]).rows.single;
      expect(row.action, ProductImportAction.invalid);
      expect(row.errors.single.field, ProductImportField.category);
      expect(row.errors.single.message, 'Category "Somaiya" not found. Use one of: Uniform, Shirts.');
    });

    test('an unknown subcategory is an error that lists the category\'s subcategories', () {
      var row = planTemplate([['A-5', 'Tie', 'Uniform', 'Polo', 'Boys', '99', 'Free', 'Blue']]).rows.single;
      expect(row.errors.single.field, ProductImportField.subcategory);
      expect(row.errors.single.message, 'Subcategory "Polo" not found in "Uniform". Use one of: Somaiya.');
    });

    test('updates: a new category clears the old subcategory; a subcategory alone uses the current category', () {
      var plan = planTemplate([
        ['B-1', '', 'Shirts', '', '', '', '', ''],
        ['B-2', '', '', 'Somaiya', '', '', '', ''],
        ['B-3', '', '', '', '', '599', '', ''],
      ], products: [
        product('B-1', subcategoryId: 'somaiya'),
        product('B-2'),
        product('B-3', subcategoryId: 'somaiya'),
      ]);
      var moved = rowOf(plan, 'B-1');
      expect(moved.draft!.categoryId, 'shirts');
      expect(moved.draft!.subcategoryId, '');
      expect(moved.changes, [ProductImportField.category, ProductImportField.subcategory]);
      var filed = rowOf(plan, 'B-2');
      expect(filed.draft!.subcategoryId, 'somaiya');
      expect(filed.changes, [ProductImportField.subcategory]);
      // An empty Subcategory cell keeps the current one.
      expect(rowOf(plan, 'B-3').draft!.subcategoryId, 'somaiya');
      expect(rowOf(plan, 'B-3').changes, [ProductImportField.price]);
    });
  });

  group('ERP file: LEVEL columns', () {
    var erp = tableOf(
      ['ITEM CODE', 'ITEM NAME', 'LEVEL1', 'LEVEL2', 'LEVEL3', 'PACK NAME', 'SHADE NAME', 'MRP'],
      [
        ['C1', 'T SHIRT A', 'BOYS', 'UNIFORM', 'SOMAIYA', 'S', 'BLUE', '300'],
        ['C2', 'T SHIRT B', 'BOYS', 'UNIFORM', 'CNMS', 'M', 'RED', '300'],
        ['C3', 'SHIRT C', 'GIRLS', 'SHIRTS', 'SOMAIYA', 'L', 'RED', '300'],
        ['C4', 'PLAIN SHIRT', 'GIRLS', 'SHIRTS', '(NIL)', 'L', 'RED', '300'],
        ['C5', 'JACKET', 'BOYS', 'WINTER WEAR', 'CNMS', 'L', 'BLACK', '900'],
      ],
    );

    ProductImportPlan planErp(ProductImportMapping mapping) {
      var next = 0;
      return ProductImportMapper.plan(
        table: erp,
        fileName: 'erp.xlsx',
        mapping: mapping,
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true,
        newProductId: () => 'new-${++next}',
      );
    }

    test('the level after the category\'s is suggested as the subcategory', () {
      var mapping = ProductImportSuggestions.suggest(erp, categories);
      expect(mapping.source(ProductImportField.gender).column, 'LEVEL1');
      expect(mapping.source(ProductImportField.category).column, 'LEVEL2');
      expect(mapping.source(ProductImportField.subcategory).column, 'LEVEL3');
      // Category values match top-level categories only, else a new category.
      expect(mapping.categoryValues, {'uniform': 'uniform', 'shirts': 'shirts', 'winter wear': '+new:Winter Wear'});
    });

    test('"Sub Category" headers are the subcategory, "Category" the category', () {
      var table = tableOf(['Code', 'Name', 'Category', 'Sub Category', 'Size', 'Color', 'MRP', 'Gender'], const []);
      var mapping = ProductImportSuggestions.suggest(table, categories);
      expect(mapping.source(ProductImportField.category).column, 'Category');
      expect(mapping.source(ProductImportField.subcategory).column, 'Sub Category');
    });

    test('values become existing subcategories of the product\'s category, else new ones', () {
      var plan = planErp(ProductImportSuggestions.suggest(erp, categories));
      expect(plan.fileErrors, isEmpty);
      expect(plan.invalidCount, 0);
      expect(rowOf(plan, 'C1').draft!.subcategoryId, 'somaiya');
      expect(rowOf(plan, 'C2').draft!.subcategoryId, ProductImportCategories.newSubId('uniform', 'Cnms'));
      expect(rowOf(plan, 'C3').draft!.subcategoryId, 'somaiya-2');
      expect(rowOf(plan, 'C4').draft!.subcategoryId, '');
      var jacket = rowOf(plan, 'C5').draft!;
      expect(jacket.categoryId, '+new:Winter Wear');
      expect(jacket.subcategoryId, ProductImportCategories.newSubId('+new:Winter Wear', 'Cnms'));

      var created = {for (var category in plan.newCategories) category.title: category.parentId};
      expect(plan.newCategories, hasLength(3));
      expect(created['Winter Wear'], '');
      expect(plan.newCategories.where((c) => c.isSubcategory).map((c) => c.parentId),
        unorderedEquals(['uniform', '+new:Winter Wear']));
    });

    test('importing creates the categories first, then their subcategories, and files the products', () async {
      await sl.reset();
      var repository = _CategoryRecorder();
      sl.registerSingleton<AdminProductRepository>(repository);
      var plan = planErp(ProductImportSuggestions.suggest(erp, categories));

      var result = await ImportProductsUseCase().call(params: ImportProductsParams(plan: plan));
      expect(result.isRight(), isTrue);
      expect([for (var draft in repository.createdCategories) '${draft.title} < ${draft.parentId}'],
        ['Winter Wear < ', 'Cnms < uniform', 'Cnms < winter-wear']);
      var rows = {for (var row in repository.importedRows.single) row.sku: row.draft!};
      expect(rows['C2']!.subcategoryId, 'uniform--cnms');
      expect(rows['C5']!.categoryId, 'winter-wear');
      expect(rows['C5']!.subcategoryId, 'winter-wear--cnms');
      expect(rows['C1']!.subcategoryId, 'somaiya');
      await sl.reset();
    });
  });
}
