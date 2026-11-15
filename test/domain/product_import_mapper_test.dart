import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapper.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_suggestions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/erp_samples.dart';

ProductImportPlan planErp({
  SpreadsheetTable ? table,
  ProductImportMapping ? mapping,
  List<ProductEntity> products = const [],
  List<CategoryEntity> ? categories,
}) {
  var next = 0;
  return ProductImportMapper.plan(
    table: table ?? ErpSamples.table,
    fileName: ErpSamples.fileName,
    mapping: mapping ?? ErpSamples.mapping,
    context: ProductImportContext(categories: categories ?? ErpSamples.categories, products: products),
    updateExisting: true,
    newProductId: () => 'new-${++next}',
  );
}

ProductImportRow rowOf(ProductImportPlan plan, String sku) => plan.rows.firstWhere((row) => row.sku == sku);

SpreadsheetTable tableOf(List<String> headers, List<List<String>> rows) => SpreadsheetTable(
  sheetName: 'Sheet1',
  headerRowNumber: 1,
  headers: headers,
  rows: [for (var i = 0; i < rows.length; i++) SpreadsheetRow(rowNumber: i + 2, cells: rows[i])],
);

void main() {
  group('grouping an ERP export (one row per size and color)', () {
    test('rows with the same ITEM NAME W/O SHADE become one product', () {
      var plan = planErp();
      expect(plan.fileErrors, isEmpty);
      expect(plan.isMapped, isTrue);
      expect(plan.sourceRowCount, 15);
      expect(plan.rows, hasLength(8));
      expect(plan.createCount, 8);
      expect(plan.notices, contains('15 rows were combined into 8 products.'));

      var kurta = rowOf(plan, 'DEMO-KURTA-101');
      expect(kurta.rowNumber, 4);
      expect(kurta.sourceRows, [4, 5, 6]);
      expect(kurta.sourceRowCount, 3);
      var draft = kurta.draft!;
      expect(draft.title, 'DEMO KURTA 101');
      expect(draft.sizes, ['01', '02']);
      expect(draft.colors.map((c) => c.title), ['Blue', 'Maroon']);
      expect(draft.gender, ProductGender.boys);
      expect(draft.categoryId, '+new:Kurta Sets');
      expect(draft.stock, isNull);
      expect(draft.sku, 'DEMO-KURTA-101');
    });

    test('a group whose prices differ uses the lowest and says so', () {
      var plan = planErp();
      var kurta = rowOf(plan, 'DEMO-KURTA-101');
      expect(kurta.draft!.price, 499);
      expect(kurta.priceVaries, isTrue);
      expect(kurta.warnings.map((w) => w.message), contains('Price varies by size (₹499 to ₹549): the lowest, ₹499, is used.'));
      var frock = rowOf(plan, 'DEMO-FROCK-22');
      expect(frock.draft!.price, 650);
      expect(frock.priceVaries, isFalse);
      expect(plan.priceVariesCount, 2);
    });

    test('genders and categories go through the value matches and the defaults', () {
      var plan = planErp();
      int genderOf(String sku) => rowOf(plan, sku).draft!.gender;
      String categoryOf(String sku) => rowOf(plan, sku).draft!.categoryId;
      expect(genderOf('DEMO-FROCK-22'), ProductGender.girls);
      expect(genderOf('DEMO-TSHIRT-HOUSE-K.G-TO-10TH'), ProductGender.kids, reason: 'UNIFORM matched to Kids');
      expect(genderOf('DEMO-SOCKS-3-PACK'), ProductGender.unisex);
      expect(genderOf('DEMO-TEE-7'), ProductGender.men);
      expect(genderOf('DEMO-NIGHT-SUIT-5'), ProductGender.women);
      expect(genderOf('DEMO-BABA-SUIT-9'), ProductGender.kids);
      // (NIL) is empty, so the defaults are used.
      expect(genderOf('DEMO-TEST-ITEM'), ProductGender.unisex);
      expect(categoryOf('DEMO-TEST-ITEM'), 'misc');
      expect(categoryOf('DEMO-FROCK-22'), 'frocks');
      expect(categoryOf('DEMO-TSHIRT-HOUSE-K.G-TO-10TH'), 'school-uniform');
      expect(plan.newCategories.map((c) => c.title), ['Kurta Sets', 'Socks', 'T Shirts', 'Night Suit', 'Baba Suit']);
      expect(plan.newCategories.every((c) => ProductImportCategories.isNew(c.categoryId)), isTrue);
    });

    test('unknown color names get the swatch of a color they name, or grey with a warning', () {
      var plan = planErp();
      var frock = rowOf(plan, 'DEMO-FROCK-22').draft!;
      expect(frock.colors.map((c) => c.title), ['Peach', 'Pink/R Blue']);
      expect(frock.colors[1].rgb, [236, 72, 153], reason: 'pink');
      var tshirt = rowOf(plan, 'DEMO-TSHIRT-HOUSE-K.G-TO-10TH').draft!;
      expect(tshirt.colors.map((c) => c.title), ['Orange', 'Green Print']);
      expect(tshirt.colors[1].rgb, [22, 163, 74]);
      expect(rowOf(plan, 'DEMO-TEE-7').draft!.colors.single.title, 'Navy Blue');

      var socks = rowOf(plan, 'DEMO-SOCKS-3-PACK');
      expect(socks.draft!.colors.single.title, 'Assorted');
      expect(socks.draft!.colors.single.rgb, ProductImportMapper.unknownColorRgb);
      expect(socks.warnings.single.message,
        'Color "Assorted" is not a known color name, so it shows as grey. Set its color in the product editor if needed.');
      expect(socks.isImportable, isTrue);
    });

    test('leading zeros of sizes are removed only when asked', () {
      var plan = planErp(mapping: ErpSamples.mapping.copyWith(trimLeadingZeros: true));
      expect(rowOf(plan, 'DEMO-KURTA-101').draft!.sizes, ['1', '2']);
      expect(rowOf(plan, 'DEMO-BABA-SUIT-9').draft!.sizes, ['0']);
      expect(rowOf(plan, 'DEMO-TEST-ITEM').draft!.sizes, ['42x42']);
    });

    test('one product per color', () {
      var mapping = ErpSamples.mapping.copyWith(groupByColor: true);
      expect(ProductImportMapper.productCount(ErpSamples.table, mapping), 11);
      var plan = planErp(mapping: mapping);
      expect(plan.rows.map((r) => r.sku), containsAll(['DEMO-KURTA-101-BLUE', 'DEMO-KURTA-101-MAROON']));
      expect(rowOf(plan, 'DEMO-KURTA-101-BLUE').sourceRows, [4, 5]);
      // A product made from one row lists no source rows.
      expect(rowOf(plan, 'DEMO-KURTA-101-MAROON').sourceRows, isEmpty);
      expect(rowOf(plan, 'DEMO-KURTA-101-BLUE').draft!.colors.single.title, 'Blue');
    });

    test('without grouping every row is a product with its own SKU column', () {
      var mapping = ErpSamples.mapping.copyWith(groupBy: '');
      expect(ProductImportMapper.productCount(ErpSamples.table, mapping), 15);
      var plan = planErp(mapping: mapping);
      expect(plan.rows, hasLength(15));
      expect(plan.rows.first.sku, 'ZX0001');
      expect(plan.rows.first.draft!.sizes, ['01']);
      expect(plan.notices.where((n) => n.contains('combined')), isEmpty);
    });

    test('importing the same export again finds the products by their SKU', () {
      var first = planErp();
      var saved = [
        for (var row in first.rows)
          ProductEntity(
            productId: row.draft!.productId,
            title: row.draft!.title,
            categoryId: ProductImportCategories.isNew(row.draft!.categoryId) ? 'created-${row.draft!.categoryId.length}' : row.draft!.categoryId,
            gender: row.draft!.gender,
            price: row.draft!.price,
            discountedPrice: row.draft!.discountedPrice,
            sizes: row.draft!.sizes,
            colors: row.draft!.colors,
            images: row.draft!.images,
            salesNumber: 0,
            createdDate: Timestamp.fromDate(DateTime(2026, 11, 1)),
            stock: row.draft!.stock,
            description: row.draft!.description,
            sku: row.draft!.sku,
          ),
      ];
      var categories = [
        ...ErpSamples.categories,
        for (var product in saved)
          if (product.categoryId.startsWith('created-'))
            CategoryEntity(categoryId: product.categoryId, title: 'x${product.categoryId}', image: ''),
      ];
      var again = planErp(products: saved, categories: categories);
      expect(again.createCount, 0);
      // Products in existing categories are unchanged; the others move to the
      // category the mapping names (here still a new one).
      expect(rowOf(again, 'DEMO-FROCK-22').action, ProductImportAction.unchanged);
      expect(rowOf(again, 'DEMO-KURTA-101').action, ProductImportAction.update);
      expect(rowOf(again, 'DEMO-KURTA-101').changes, [ProductImportField.category]);

      // The SKUs do not depend on the order of the rows.
      var reversed = SpreadsheetTable(
        sheetName: ErpSamples.sheetName,
        headerRowNumber: 3,
        headers: ErpSamples.headers,
        rows: ErpSamples.rows.reversed.toList(),
      );
      expect(planErp(table: reversed).rows.map((r) => r.sku).toSet(), first.rows.map((r) => r.sku).toSet());
    });
  });

  group('SKUs made from the group', () {
    test('are upper case with - between words, and stable', () {
      expect(ProductImportMapper.skuFromKey('Boys Kurta Suit 7548'), 'BOYS-KURTA-SUIT-7548');
      expect(ProductImportMapper.skuFromKey('t shirt f/s 2102'), 'T-SHIRT-F/S-2102');
      expect(ProductImportMapper.skuFromKey("(kids) men's & boys' tee."), 'KIDS-MEN-S-BOYS-TEE');
      expect(ProductImportMapper.skuFromKey('T SHIRT', unique: 't shirt'), ProductImportMapper.skuFromKey('T SHIRT', unique: 't shirt'));
    });

    test('long values are cut and get a code so they stay unique', () {
      var long = 'A VERY LONG ITEM NAME WITHOUT SHADE FOR A SCHOOL UNIFORM SHIRT SET 2026 EDITION';
      var sku = ProductImportMapper.skuFromKey(long);
      expect(sku.length, lessThanOrEqualTo(64));
      expect(sku, startsWith('A-VERY-LONG-ITEM-NAME'));
      expect(sku, isNot(ProductImportMapper.skuFromKey('$long 2')));
      expect(RegExp(r'^[A-Z0-9][A-Z0-9._/-]*$').hasMatch(sku), isTrue);
    });

    test('two groups that would get the same SKU both get a code', () {
      var table = tableOf(['Style', 'Size', 'Color', 'MRP', 'Category', 'For'], [
        ['T SHIRT', 'M', 'Black', '399', 'Tees', 'Men'],
        ['T-SHIRT', 'M', 'Black', '399', 'Tees', 'Men'],
        ['T SHIRT', 'L', 'Black', '399', 'Tees', 'Men'],
      ]);
      var mapping = ProductImportSuggestions.suggest(table, [CategoryEntity(categoryId: 'tees', title: 'Tees', image: '')]);
      expect(mapping.groupBy, 'Style');
      var plan = ProductImportMapper.plan(
        table: table,
        fileName: 'tees.csv',
        mapping: mapping.withSource(ProductImportField.title, const ImportFieldSource(column: 'Style')),
        context: ProductImportContext(categories: [CategoryEntity(categoryId: 'tees', title: 'Tees', image: '')], products: const []),
        updateExisting: true,
        newProductId: () => 'id',
      );
      var skus = plan.rows.map((r) => r.sku).toList();
      expect(skus, hasLength(2));
      expect(skus.toSet(), hasLength(2));
      expect(skus.every((sku) => RegExp(r'^T-SHIRT-[0-9A-Z]{7}$').hasMatch(sku)), isTrue, reason: '$skus');
      expect(plan.invalidCount, 0);
    });
  });

  group('problems and errors', () {
    test('a complete mapping has no problems', () {
      expect(ProductImportMapper.problems(ErpSamples.table, ErpSamples.mapping, ErpSamples.categories), isEmpty);
    });

    test('required fields, unmatched genders and categories are listed', () {
      var mapping = ErpSamples.mapping
        .withSource(ProductImportField.sizes, ImportFieldSource.none)
        .withSource(ProductImportField.price, ImportFieldSource.none)
        .withSource(ProductImportField.gender, const ImportFieldSource(column: 'LEVEL1'))
        .withGenderValue('uniform', null)
        .withCategoryValue('socks', null)
        .copyWith(groupBy: '');
      var problems = ProductImportMapper.problems(ErpSamples.table, mapping, ErpSamples.categories);
      expect(problems, [
        'Choose a column for Price.',
        'Choose a column or a value for Sizes.',
        'Choose a gender for UNIFORM, or a gender for every other value.',
      ]);
      // The category default covers the unmatched SOCKS value.
      var withoutDefault = mapping.withSource(ProductImportField.category, const ImportFieldSource(column: 'LEVEL2'));
      expect(ProductImportMapper.problems(ErpSamples.table, withoutDefault, ErpSamples.categories),
        contains('Choose a category for SOCKS.'));
      var noSku = mapping.withSource(ProductImportField.sku, ImportFieldSource.none);
      expect(ProductImportMapper.problems(ErpSamples.table, noSku, ErpSamples.categories),
        contains('Choose the SKU column, or group rows into products (the SKU is then made from the group).'));
    });

    test('a value without a match makes its product an error, with the reason', () {
      var mapping = ErpSamples.mapping
        .withSource(ProductImportField.gender, const ImportFieldSource(column: 'LEVEL1'))
        .withGenderValue('uniform', null);
      var row = rowOf(planErp(mapping: mapping), 'DEMO-TSHIRT-HOUSE-K.G-TO-10TH');
      expect(row.action, ProductImportAction.invalid);
      expect(row.draft, isNull);
      expect(row.errors.map((e) => e.message), [
        'Gender "UNIFORM" is not matched to Men, Women, Unisex, Boys, Girls or Kids. Choose one for it in "Match your columns".',
      ]);
      expect(row.sourceRows, [10, 11, 12]);
    });

    test('more than 60 sizes in a group is an error of that product only', () {
      var rows = [
        for (var i = 1; i <= 61; i++) ['TRACK PANT 9', '$i', 'Black', '499', 'Pants', 'Boys'],
        ['TRACK PANT 10', 'M', 'Black', '499', 'Pants', 'Boys'],
      ];
      var table = tableOf(['Style', 'Size', 'Color', 'MRP', 'Category', 'For'], rows);
      var categories = [CategoryEntity(categoryId: 'pants', title: 'Pants', image: '')];
      var mapping = ProductImportSuggestions.suggest(table, categories)
        .withSource(ProductImportField.title, const ImportFieldSource(column: 'Style'));
      var plan = ProductImportMapper.plan(
        table: table, fileName: 'pants.csv', mapping: mapping,
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true, newProductId: () => 'id',
      );
      expect(plan.invalidCount, 1);
      expect(plan.createCount, 1);
      expect(rowOf(plan, 'TRACK-PANT-9').errors.single.message, 'Use at most 60 sizes. This row has 61.');
    });

    test('a row without a grouping value is a product of its own; empty colors take the fixed value', () {
      var table = tableOf(['Code', 'Style', 'Size', 'Color', 'MRP', 'Category', 'For'], [
        ['A1', 'POLO 1', 'M', '(NIL)', '499', 'Tees', 'Men'],
        ['A2', 'POLO 1', 'L', 'NA', '499', 'Tees', 'Men'],
        ['A3', '(NIL)', 'M', 'Black', '299', 'Tees', 'Men'],
      ]);
      var categories = [CategoryEntity(categoryId: 'tees', title: 'Tees', image: '')];
      var mapping = ProductImportSuggestions.suggest(table, categories)
        .withSource(ProductImportField.title, const ImportFieldSource(column: 'Style'))
        .withSource(ProductImportField.colors, const ImportFieldSource(column: 'Color', value: 'Assorted'));
      expect(mapping.source(ProductImportField.sku).column, 'Code');
      expect(mapping.groupBy, 'Style');
      var plan = ProductImportMapper.plan(
        table: table, fileName: 'polo.csv', mapping: mapping,
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true, newProductId: () => 'id',
      );
      expect(plan.rows.map((r) => r.sku), ['POLO-1', 'A3']);
      var polo = plan.rows.first;
      expect(polo.draft!.colors.single.title, 'Assorted');
      expect(polo.draft!.colors.single.rgb, ProductImportMapper.unknownColorRgb);
      // The admin chose that value: no warning about it.
      expect(polo.warnings, isEmpty);
      // The row without a style has no title.
      expect(plan.rows.last.errors.single.message, 'Fill in Title: it is required for a new product.');

      var withoutSku = mapping.withSource(ProductImportField.sku, ImportFieldSource.none);
      var refused = ProductImportMapper.plan(
        table: table, fileName: 'polo.csv', mapping: withoutSku,
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true, newProductId: () => 'id',
      );
      expect(refused.rows.last.errors.first.message, startsWith('Rows are grouped by "Style", but this row has no value there.'));
    });

    test('stock is summed over the group', () {
      var table = tableOf(['Style', 'Size', 'Color', 'MRP', 'Category', 'For', 'Closing Qty'], [
        ['POLO 1', 'M', 'Black', '499', 'Tees', 'Men', '3'],
        ['POLO 1', 'L', 'Black', '499', 'Tees', 'Men', '4'],
        ['POLO 1', 'XL', 'Black', '499', 'Tees', 'Men', ''],
      ]);
      var categories = [CategoryEntity(categoryId: 'tees', title: 'Tees', image: '')];
      var mapping = ProductImportSuggestions.suggest(table, categories);
      expect(mapping.source(ProductImportField.stock).column, 'Closing Qty');
      var plan = ProductImportMapper.plan(
        table: table, fileName: 'polo.csv',
        mapping: mapping.withSource(ProductImportField.title, const ImportFieldSource(column: 'Style')),
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true, newProductId: () => 'id',
      );
      expect(plan.rows.single.draft!.stock, 7);
      expect(plan.rows.single.draft!.sizes, ['M', 'L', 'XL']);
    });
  });

  group('suggestions', () {
    test('match the ERP columns by name and by their values', () {
      var mapping = ProductImportSuggestions.suggest(ErpSamples.table, ErpSamples.categories);
      String column(ProductImportField field) => mapping.source(field).column;
      expect(column(ProductImportField.sku), 'ITEM CODE');
      expect(column(ProductImportField.title), 'ITEM NAME W/O SHADE');
      expect(column(ProductImportField.category), 'LEVEL2');
      expect(column(ProductImportField.gender), 'LEVEL1');
      expect(column(ProductImportField.price), 'MRP');
      expect(column(ProductImportField.sizes), 'PACK NAME');
      expect(column(ProductImportField.colors), 'SHADE NAME');
      expect(column(ProductImportField.description), 'ITEM DESCRIPTION');
      expect(column(ProductImportField.stock), '');
      expect(column(ProductImportField.images), '');
      expect(mapping.groupBy, 'ITEM NAME W/O SHADE');
      expect(mapping.headerRow, 3);
      expect(mapping.genderValues, {'boys': 4, 'girls': 5, 'unisex': 3, 'mens': 1, 'ladies': 2, 'kids': 6});
      expect(mapping.categoryValues, {
        'kurta sets': '+new:Kurta Sets',
        'frocks': 'frocks',
        'school': 'school-uniform',
        'socks': '+new:Socks',
        't shirts': '+new:T Shirts',
        'night suit': '+new:Night Suit',
        'baba suit': '+new:Baba Suit',
      });
      expect(ProductImportMapper.problems(ErpSamples.table, mapping, ErpSamples.categories),
        ['Choose a gender for UNIFORM, or a gender for every other value.']);
    });

    test('a saved mapping wins where the file has its columns', () {
      var saved = ErpSamples.mapping.copyWith(trimLeadingZeros: true, groupByColor: true)
        .withSource(ProductImportField.stock, const ImportFieldSource(column: 'GONE'));
      var mapping = ProductImportSuggestions.suggest(ErpSamples.table, ErpSamples.categories, saved: saved);
      expect(mapping.trimLeadingZeros, isTrue);
      expect(mapping.groupByColor, isTrue);
      expect(mapping.genderValues['uniform'], 6);
      expect(mapping.source(ProductImportField.gender), const ImportFieldSource(column: 'LEVEL1', value: '3'));
      expect(mapping.source(ProductImportField.stock).column, '', reason: 'no GONE column');
      expect(ProductImportMapper.problems(ErpSamples.table, mapping, ErpSamples.categories), isEmpty);
    });

    test('a field the admin left out stays out for the same layout, and is suggested for another', () {
      var saved = ErpSamples.mapping.withSource(ProductImportField.description, ImportFieldSource.none);
      var same = ProductImportSuggestions.suggest(ErpSamples.table, ErpSamples.categories, saved: saved);
      expect(same.source(ProductImportField.description).isSet, isFalse);
      var moved = ErpSamples.table.withHeaderRow(2)!.withHeaderRow(3)!;
      var other = SpreadsheetTable(sheetName: 'Report', headerRowNumber: 3,
        headers: [...ErpSamples.headers.take(14), 'STOCK QTY', ''], rows: moved.rows);
      var suggested = ProductImportSuggestions.suggest(other, ErpSamples.categories, saved: saved);
      expect(suggested.source(ProductImportField.description).column, 'ITEM DESCRIPTION');
      expect(suggested.source(ProductImportField.stock).column, 'STOCK QTY');
    });

    test('matches to deleted categories are dropped and suggested again', () {
      var saved = ErpSamples.mapping.withCategoryValue('frocks', 'deleted-id');
      var mapping = ProductImportSuggestions.suggest(ErpSamples.table, ErpSamples.categories, saved: saved);
      expect(mapping.categoryValues['frocks'], 'frocks');
    });

    test('a new category that exists by now resolves to it', () {
      var categories = [...ErpSamples.categories, CategoryEntity(categoryId: 'socks', title: 'Socks', image: '')];
      expect(ProductImportCategories.resolve('+new:SOCKS', categories)!.categoryId, 'socks');
      expect(ProductImportCategories.resolve('+new:Caps', categories)!.title, 'Caps');
      expect(ProductImportCategories.resolve('gone', categories), isNull);
    });
  });

  group('the saved document', () {
    test('round-trips', () {
      var mapping = ErpSamples.mapping.copyWith(trimLeadingZeros: true);
      var map = mapping.toMap();
      expect(map.keys.toSet(), {'version', 'headerRow', 'headers', 'columns', 'fixedValues', 'groupBy',
        'groupByColor', 'trimLeadingZeros', 'genderValues', 'categoryValues'});
      expect(map['columns'], containsPair('gender', 'LEVEL1'));
      expect(map['fixedValues'], {'category': 'misc', 'gender': '3'});
      var back = ProductImportMapping.fromMap(map)!;
      expect(back.headerRow, 3);
      expect(back.headers, ErpSamples.headers);
      expect(back.fields, mapping.fields);
      expect(back.groupBy, mapping.groupBy);
      expect(back.trimLeadingZeros, isTrue);
      expect(back.genderValues, mapping.genderValues);
      expect(back.categoryValues, mapping.categoryValues);
      expect(back.matchesLayout(ErpSamples.table), isTrue);
    });

    test('unreadable documents and entries are ignored', () {
      expect(ProductImportMapping.fromMap(null), isNull);
      expect(ProductImportMapping.fromMap({'version': 2, 'headerRow': 1, 'headers': []}), isNull);
      expect(ProductImportMapping.fromMap({'version': 1, 'headerRow': 1, 'headers': ['A']}), isNull,
        reason: 'headers are one text');
      var mapping = ProductImportMapping.fromMap({
        'version': 1, 'headerRow': 1, 'headers': 'A\u001fB',
        'columns': {'sku': 'A', 'nope': 'B', 'title': 5},
        'fixedValues': {'gender': '4', 'price': '99'},
        'genderValues': {'boys': 4, 'x': 9, 'y': 'girls', 'z': 2.0},
        'categoryValues': {'a': 'cat', 'b': 3, 'c': ''},
      })!;
      expect(mapping.fields, {
        ProductImportField.sku: const ImportFieldSource(column: 'A'),
        ProductImportField.gender: const ImportFieldSource(value: '4'),
      });
      expect(mapping.genderValues, {'boys': 4, 'z': 2});
      expect(mapping.categoryValues, {'a': 'cat'});
      expect(mapping.headers, ['A', 'B']);
    });

    test('stays within the limits firestore.rules checks', () {
      var long = 'x' * 250;
      var mapping = ProductImportMapping(
        headerRow: 1,
        headers: [for (var i = 0; i < 400; i++) '$long$i'],
        fields: {ProductImportField.title: ImportFieldSource(column: long)},
        genderValues: {for (var i = 0; i < 300; i++) '$long$i': 1},
        categoryValues: {for (var i = 0; i < 600; i++) '$long$i': long},
      );
      var map = mapping.toMap();
      int total(Iterable<String> texts) => texts.fold(0, (length, text) => length + text.length);
      expect((map['headers'] as String).length, lessThanOrEqualTo(30300));
      var headers = (map['headers'] as String).split(ProductImportMapping.headerSeparator);
      expect(headers.length, lessThanOrEqualTo(300));
      expect(total(headers), lessThanOrEqualTo(30000));
      expect(headers.every((h) => h.length <= 200), isTrue);
      expect((map['columns'] as Map)['title'], hasLength(200));
      var genders = map['genderValues'] as Map<String, int>;
      expect(genders.length, lessThanOrEqualTo(200));
      expect(total(genders.keys), lessThanOrEqualTo(20000));
      var categories = map['categoryValues'] as Map<String, String>;
      expect(categories.length, lessThanOrEqualTo(500));
      expect(total(categories.keys), lessThanOrEqualTo(50000));
      expect(total(categories.values), lessThanOrEqualTo(50000));
    });

    test('created categories replace the new ones', () {
      var created = {'+new:Socks': CategoryEntity(categoryId: 'socks', title: 'Socks', image: '')};
      var mapping = ErpSamples.mapping
        .withSource(ProductImportField.category, const ImportFieldSource(column: 'LEVEL2', value: '+new:Socks'))
        .withCreatedCategories(created);
      expect(mapping.categoryValues['socks'], 'socks');
      expect(mapping.categoryValues['kurta sets'], '+new:Kurta Sets');
      expect(mapping.source(ProductImportField.category).value, 'socks');
    });

    test('a file with other headers or another header row does not match', () {
      var mapping = ErpSamples.mapping;
      var other = SpreadsheetTable(sheetName: 'Report', headerRowNumber: 3, headers: [...ErpSamples.headers.take(5), 'NEW'], rows: const []);
      expect(mapping.matchesLayout(other), isFalse);
      const moved = SpreadsheetTable(sheetName: 'Report', headerRowNumber: 1, headers: ErpSamples.headers, rows: []);
      expect(mapping.matchesLayout(moved), isFalse);
      // Case, spaces and empty trailing columns do not matter.
      var same = SpreadsheetTable(sheetName: 'Report', headerRowNumber: 3,
        headers: [for (var h in ErpSamples.headers.take(14)) ' ${h.toLowerCase()} '], rows: const []);
      expect(mapping.matchesLayout(same), isTrue);
    });
  });

  group('header row', () {
    test('another header row can be chosen, and back', () {
      var table = ErpSamples.table;
      expect(table.headerRowChoices.map((r) => r.rowNumber).take(4), [2, 3, 4, 5]);
      var title = table.withHeaderRow(2)!;
      expect(title.headerRowNumber, 2);
      expect(title.headers.first, ErpSamples.title);
      expect(title.rows.first.rowNumber, 3);
      expect(title.rows.first.cells.first, 'SNO.');
      expect(title.rows, hasLength(16));
      var back = title.withHeaderRow(3)!;
      expect(back.headers, ErpSamples.headers);
      expect(back.rows, hasLength(15));
      expect(back.leadingRows.single.rowNumber, 2);
      expect(table.withHeaderRow(99), isNull);
    });
  });

  test('values that mean nothing are placeholders', () {
    var table = tableOf(['A'], [['(NIL)'], ['NA'], ['n/a'], ['-'], ['Boys'], ['boys'], ['0']]);
    var values = ImportColumns.distinctValues(table, 0);
    expect(values.map((v) => '${v.value}=${v.count}'), ['Boys=2', '0=1']);
  });

  test('colors keep their swatch when their name is known', () {
    var color = ProductColorEntity(title: 'Maroon', rgb: [128, 0, 0]);
    var plan = planErp();
    expect(rowOf(plan, 'DEMO-KURTA-101').draft!.colors[1].rgb, color.rgb);
  });
}
