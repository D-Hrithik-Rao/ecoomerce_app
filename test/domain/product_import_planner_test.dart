import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_planner.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_values.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

/// Template header row.
final templateHeaders = [for (var column in ProductImportColumns.all) column.templateHeader];

/// A complete, valid new product row keyed by column header.
const validRow = <String, String>{
  'SKU': 'BF-TEE-001',
  'Title': 'Cotton Crew T-Shirt',
  'Category': 'T-Shirts',
  'Gender': 'Men',
  'Price': '799',
  'Discounted price': '599',
  'Stock': '25',
  'Sizes': 'S, M, L',
  'Colors': 'Black, Mint #98FF98',
  'Image URLs': 'https://example.com/tee-front.jpg, https://example.com/tee-back.jpg',
  'Description': 'Soft 100% cotton.',
  'Hidden': 'No',
};

final categories = [
  CategoryEntity(categoryId: 'jeans', title: 'Jeans', image: 'https://example.com/jeans.jpg'),
  CategoryEntity(categoryId: 'shirts', title: 'Shirts', image: 'https://example.com/shirts.jpg'),
  CategoryEntity(categoryId: 't-shirts', title: 'T-Shirts', image: 'https://example.com/tshirts.jpg'),
];

ProductEntity product({
  String id = 'p-1',
  String sku = 'BF-001',
  String title = 'Blue Shirt',
  String categoryId = 'shirts',
  int gender = 1,
  num price = 1499,
  num discountedPrice = 999,
  List<String> sizes = const ['S', 'M'],
  List<ProductColorEntity> ? colors,
  List<String> images = const ['https://example.com/blue.jpg'],
  int salesNumber = 12,
  int ? stock = 5,
  bool archived = false,
  String description = 'Oxford cotton shirt.',
}) {
  return ProductEntity(
    categoryId: categoryId,
    colors: colors ?? [ProductColorEntity(title: 'Blue', rgb: [37, 99, 235])],
    createdDate: Timestamp.fromDate(DateTime(2026, 9, 1)),
    discountedPrice: discountedPrice,
    gender: gender,
    images: images,
    price: price,
    sizes: sizes,
    productId: id,
    salesNumber: salesNumber,
    title: title,
    stock: stock,
    archived: archived,
    description: description,
    sku: sku,
  );
}

class Planned {
  final ProductImportPlan plan;
  final List<String> ids;

  Planned(this.plan, this.ids);

  ProductImportRow get row => plan.rows.single;
}

/// Plans [rows] (maps keyed by header) under [headers].
Planned planRows(
  List<Map<String, String>> rows, {
  List<String> ? headers,
  List<ProductEntity> products = const [],
  List<CategoryEntity> ? categoryList,
  bool updateExisting = true,
  int headerRowNumber = 1,
}) {
  var columns = headers ?? templateHeaders;
  var ids = <String>[];
  var table = SpreadsheetTable(
    sheetName: 'Products',
    headerRowNumber: headerRowNumber,
    headers: columns,
    rows: [
      for (var i = 0; i < rows.length; i++)
        SpreadsheetRow(
          rowNumber: headerRowNumber + 1 + i,
          cells: [
            for (var header in columns) rows[i][header.replaceAll(' *', '')] ?? rows[i][header] ?? '',
          ],
        ),
    ],
  );
  var plan = ProductImportPlanner.plan(
    table: table,
    fileName: 'products.xlsx',
    context: ProductImportContext(categories: categoryList ?? categories, products: products),
    updateExisting: updateExisting,
    newProductId: () {
      var id = 'new-${ids.length + 1}';
      ids.add(id);
      return id;
    },
  );
  return Planned(plan, ids);
}

/// One valid row with [overrides] applied ('' clears a cell).
Planned planOne(Map<String, String> overrides, {
  List<ProductEntity> products = const [],
  List<CategoryEntity> ? categoryList,
  bool updateExisting = true,
}) {
  return planRows(
    [{...validRow, ...overrides}],
    products: products,
    categoryList: categoryList,
    updateExisting: updateExisting,
  );
}

/// An update row: only the SKU and [values] are filled in.
Planned planUpdate(Map<String, String> values, {List<ProductEntity> ? products, bool updateExisting = true}) {
  return planRows(
    [{'SKU': 'BF-001', ...values}],
    products: products ?? [product()],
    updateExisting: updateExisting,
  );
}

List<String> errorsOn(ProductImportRow row, ProductImportField field) =>
  [for (var issue in row.errors) if (issue.field == field) issue.message];

/// [message] is the exact text or a matcher.
void expectInvalid(ProductImportRow row, ProductImportField field, Object message) {
  expect(row.action, ProductImportAction.invalid, reason: row.errors.map((e) => e.message).join('\n'));
  expect(row.draft, isNull);
  expect(errorsOn(row, field), contains(message), reason: row.errors.map((e) => '${e.field}: ${e.message}').join('\n'));
}

void expectCreate(ProductImportRow row) {
  expect(row.action, ProductImportAction.create, reason: row.errors.map((e) => '${e.field}: ${e.message}').join('\n'));
}

void main() {
  group('columns', () {
    test('a complete template row becomes a new product', () {
      var planned = planOne({});
      var row = planned.row;
      expectCreate(row);
      expect(planned.plan.fileErrors, isEmpty);
      expect(planned.plan.notices, isEmpty);
      expect(planned.plan.sheetName, 'Products');
      expect(planned.plan.fileName, 'products.xlsx');
      expect(planned.plan.createCount, 1);
      expect(planned.plan.canImport, isTrue);
      expect(row.rowNumber, 2);
      expect(row.sku, 'BF-TEE-001');
      expect(row.title, 'Cotton Crew T-Shirt');
      expect(row.errors, isEmpty);
      expect(row.warnings, isEmpty);
      expect(row.existing, isNull);

      var draft = row.draft!;
      expect(draft.productId, 'new-1');
      expect(draft.isNew, isTrue);
      expect(draft.sku, 'BF-TEE-001');
      expect(draft.title, 'Cotton Crew T-Shirt');
      expect(draft.categoryId, 't-shirts');
      expect(draft.gender, 1);
      expect(draft.price, 799);
      expect(draft.discountedPrice, 599);
      expect(draft.stock, 25);
      expect(draft.sizes, ['S', 'M', 'L']);
      expect(draft.colors.map((c) => c.title), ['Black', 'Mint']);
      expect(draft.colors[1].rgb, [152, 255, 152]);
      expect(draft.images, ['https://example.com/tee-front.jpg', 'https://example.com/tee-back.jpg']);
      expect(draft.description, 'Soft 100% cotton.');
      expect(draft.archived, isFalse);
      expect(draft.salesNumber, 0);
      expect(draft.createdDate, isNull);
    });

    test('aliases, brackets, stars and odd spacing in headers are recognised', () {
      var headers = ['Product Code', 'Product Name', 'Category Name', ' GENDER ', 'Price (Rs) *', 'Sale Price',
        'Qty', 'Size', 'Colour', 'Images', 'Details', 'Archived'];
      var values = [
        'bf-alias-1', 'Linen Shirt', 'Shirts', 'Women', '₹1,299.50', '999', '7', 'M', 'White',
        'https://example.com/linen.jpg', 'Breathable.', 'yes',
      ];
      var plan = ProductImportPlanner.plan(
        table: SpreadsheetTable(
          sheetName: 'Sheet1',
          headerRowNumber: 3,
          headers: headers,
          rows: [SpreadsheetRow(rowNumber: 4, cells: values)],
        ),
        fileName: 'export.csv',
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: false,
        newProductId: () => 'id-1',
      );
      expect(plan.fileErrors, isEmpty);
      var row = plan.rows.single;
      expectCreate(row);
      var draft = row.draft!;
      expect(draft.sku, 'BF-ALIAS-1');
      expect(draft.gender, 2);
      expect(draft.price, 1299.5);
      expect(draft.discountedPrice, 999);
      expect(draft.stock, 7);
      expect(draft.archived, isTrue);
      expect(draft.description, 'Breathable.');
    });

    test('a missing required column is a file error and nothing is planned', () {
      var headers = templateHeaders.where((h) => !h.startsWith('Category')).toList();
      var plan = planRows([validRow], headers: headers, headerRowNumber: 3).plan;
      expect(plan.fileErrors, [
        'The "Category" column is missing. Add it to the header row (row 3). '
          'It can stay empty in rows that update existing products.',
      ]);
      expect(plan.rows, isEmpty);
      expect(plan.canImport, isFalse);
      expect(plan.importableRows, isEmpty);
    });

    test('several missing columns are listed together', () {
      var plan = planRows([{'SKU': 'BF-1', 'Title': 'Tee'}], headers: ['SKU', 'Title', 'Stock']).plan;
      expect(plan.fileErrors.single, startsWith('These columns are missing: Category, Gender, Price, Sizes, Colors.'));
    });

    test('two columns for the same field are a file error', () {
      var plan = planRows([validRow], headers: [...templateHeaders, 'MRP']).plan;
      expect(plan.fileErrors, ['The columns "Price *" and "MRP" both mean Price. Keep only one of them.']);
      expect(plan.rows, isEmpty);

      plan = planRows([validRow], headers: [...templateHeaders, 'Qty', 'Quantity']).plan;
      expect(plan.fileErrors, ['The columns "Stock", "Qty" and "Quantity" all mean Stock. Keep only one of them.']);
    });

    test('unknown columns are ignored and listed in the notices', () {
      var planned = planRows([{...validRow, 'Cost price': '300'}], headers: [...templateHeaders, 'Cost price', '']);
      expect(planned.plan.fileErrors, isEmpty);
      expect(planned.plan.notices, ['The column "Cost price" is not used and was ignored.']);
      expectCreate(planned.row);

      var plan = planRows([validRow], headers: [...templateHeaders, 'Cost', 'Supplier']).plan;
      expect(plan.notices, ['These columns are not used and were ignored: "Cost", "Supplier".']);
    });

    test('columns with values but no name are named by their letter in the notices', () {
      // A cleared "Hidden" header (column L) over a hidden product.
      var headers = [...templateHeaders.take(11), ''];
      var planned = planRows([{...validRow, '': 'Yes'}], headers: headers, headerRowNumber: 3);
      expect(planned.plan.notices, ['Column L has values but no name in row 3, so it was ignored. If you need it, '
        'type its name in row 3 (e.g. Hidden) and upload the file again.']);
      expectCreate(planned.row);
      expect(planned.row.draft!.archived, isFalse);

      // Several, also in the middle; an unnamed column without values is not mentioned.
      var plan = ProductImportPlanner.plan(
        table: SpreadsheetTable(
          sheetName: 'Products',
          headerRowNumber: 1,
          headers: [...templateHeaders, '', '', 'Notes', ''],
          rows: [
            SpreadsheetRow(rowNumber: 2, cells: [for (var header in templateHeaders) validRow[header.replaceAll(' *', '')] ?? '', 'x', '', 'n', '']),
            SpreadsheetRow(rowNumber: 3, cells: [for (var header in templateHeaders) validRow[header.replaceAll(' *', '')] ?? '', '', '', '', 'y']),
          ],
        ),
        fileName: 'products.csv',
        context: ProductImportContext(categories: categories, products: const []),
        updateExisting: true,
        newProductId: () => 'id',
      );
      expect(plan.notices, [
        'The column "Notes" is not used and was ignored.',
        'Columns M, P have values but no name in row 1, so they were ignored. If you need them, type their names '
          'in row 1 (e.g. Hidden) and upload the file again.',
      ]);
    });

    test('column letters follow spreadsheet apps', () {
      expect(ProductImportColumns.letters(0), 'A');
      expect(ProductImportColumns.letters(11), 'L');
      expect(ProductImportColumns.letters(25), 'Z');
      expect(ProductImportColumns.letters(26), 'AA');
      expect(ProductImportColumns.letters(51), 'AZ');
      expect(ProductImportColumns.letters(52), 'BA');
      expect(ProductImportColumns.letters(701), 'ZZ');
      expect(ProductImportColumns.letters(702), 'AAA');
      expect(ProductImportColumns.letters(999), 'ALL');
    });

    test('the column help says what an empty cell does for new and for existing products', () {
      for (var field in [ProductImportField.discountedPrice, ProductImportField.stock, ProductImportField.hidden]) {
        var help = ProductImportColumns.of(field).help;
        expect(help, contains('for a new product'), reason: help);
        expect(help, contains('an existing product keeps'), reason: help);
      }
      expect(ProductImportColumns.of(ProductImportField.discountedPrice).help, contains('Enter 0 to remove a discount.'));

      // As the help says: in an update row 0 removes the discount, an empty cell keeps it.
      expect(planUpdate({'Discounted price': '0'}).row.draft!.discountedPrice, 0);
      expect(planUpdate({'Discounted price': '', 'Stock': '9'}).row.draft!.discountedPrice, 999);
    });

    test('a sheet without any known column says so once', () {
      var plan = planRows([{'Name of thing': 'x'}], headers: ['Name of thing', 'Amount']).plan;
      expect(plan.fileErrors.single, startsWith('No product columns were found in row 1.'));
    });

    test('a file without data rows is a file error', () {
      var plan = planRows([]).plan;
      expect(plan.fileErrors, ['The file has no products. Add one product per row below the header row and upload it again.']);
      expect(plan.canImport, isFalse);
    });

    test('rows with text only in ignored columns are skipped with a notice', () {
      var plan = planRows([{'Notes': 'total'}, {'Notes': 'checked'}], headers: [...templateHeaders, 'Notes']).plan;
      expect(plan.fileErrors, ['The file has no products. Add one product per row below the header row and upload it again.']);
      expect(plan.notices, contains('Rows 2, 3 were skipped: they only have text in ignored columns.'));

      var planned = planRows([validRow, {'Notes': 'total'}], headers: [...templateHeaders, 'Notes']);
      expect(planned.plan.fileErrors, isEmpty);
      expect(planned.plan.rows, hasLength(1));
      expect(planned.plan.notices, contains('Row 3 was skipped: it only has text in ignored columns.'));
    });

    test('large files are planned: 10,000 rows are fine, more than 20,000 is a file error', () {
      Map<String, String> numbered(int i) => {...validRow, 'SKU': 'BF-$i', 'Title': 'Tee $i'};
      var planned = planRows([for (var i = 0; i < 10000; i++) numbered(i)]);
      expect(planned.plan.fileErrors, isEmpty);
      expect(planned.plan.createCount, 10000);
      expect(planned.ids.toSet(), hasLength(10000));

      var plan = planRows([for (var i = 0; i <= ProductImportColumns.maxRows; i++) numbered(i)]).plan;
      expect(plan.fileErrors, ['The file has 20001 products. Upload at most 20,000 products per file: split it into smaller files.']);
      expect(plan.rows, isEmpty);
    });
  });

  group('SKU', () {
    test('is normalised: spaces removed, upper case', () {
      var row = planOne({'SKU': ' bf tee  01 '}).row;
      expectCreate(row);
      expect(row.sku, 'BFTEE01');
      expect(row.draft!.sku, 'BFTEE01');
    });

    test('is required, must use the allowed characters and at most 64 characters', () {
      expectInvalid(planOne({'SKU': ''}).row, ProductImportField.sku,
        'Enter an SKU. Every product needs its own code, e.g. BF-TSHIRT-001.');
      expectInvalid(planOne({'SKU': 'BF#001'}).row, ProductImportField.sku,
        'SKU "BF#001" is not valid. Use only letters, digits and - _ . / in the SKU, starting with a letter or digit.');
      expectInvalid(planOne({'SKU': '-BF001'}).row, ProductImportField.sku, startsWith('SKU "-BF001" is not valid.'));
      expectInvalid(planOne({'SKU': 'A' * 65}).row, ProductImportField.sku, endsWith('Keep the SKU under 64 characters.'));
      expectCreate(planOne({'SKU': 'A' * 64}).row);
      expectCreate(planOne({'SKU': 'bf_tee.01/xl-2'}).row);
    });

    test('used in several rows of the file makes all of them invalid', () {
      var plan = planRows([
        {...validRow, 'SKU': 'BF-1'},
        {...validRow, 'SKU': 'BF-2'},
        {...validRow, 'SKU': 'bf-1'},
        {...validRow, 'SKU': ' BF-1'},
      ]).plan;
      expect(plan.rows.map((row) => row.action), [
        ProductImportAction.invalid,
        ProductImportAction.create,
        ProductImportAction.invalid,
        ProductImportAction.invalid,
      ]);
      expect(errorsOn(plan.rows[0], ProductImportField.sku), ['SKU "BF-1" is in rows 2, 4 and 5. Use each SKU in one row only.']);
      expect(plan.invalidCount, 3);
      expect(plan.importableRows.single.sku, 'BF-2');
    });

    test('an existing SKU updates that product, matched case- and space-insensitively', () {
      var row = planUpdate({'SKU': ' bf-001 ', 'Price': '1599'}).row;
      expect(row.action, ProductImportAction.update);
      expect(row.existing!.productId, 'p-1');
      expect(row.draft!.productId, 'p-1');
      expect(row.draft!.isNew, isFalse);
      expect(row.changes, [ProductImportField.price]);
      expect(row.title, 'Blue Shirt');
    });

    test('an existing SKU is refused when updates are off', () {
      var row = planUpdate({'Price': '1599'}, updateExisting: false).row;
      expectInvalid(row, ProductImportField.sku,
        'SKU "BF-001" already belongs to "Blue Shirt". Turn on "Update existing products" to update it, or use a new SKU.');
      expect(row.title, 'Blue Shirt');
      expect(row.existing, isNull);
    });

    test('an SKU shared by several existing products is refused', () {
      var row = planUpdate({'Price': '1599'}, products: [
        product(),
        product(id: 'p-2', title: 'Blue Shirt (old)', sku: 'bf-001'),
      ]).row;
      expectInvalid(row, ProductImportField.sku, startsWith('SKU "BF-001" is used by 2 products: "Blue Shirt", "Blue Shirt (old)".'));
    });

    test('a formula in the SKU cell asks for the value', () {
      var row = planOne({'SKU': '=CONCAT("BF-",A2)'}).row;
      expectInvalid(row, ProductImportField.sku, startsWith('SKU has a formula ("=CONCAT("BF-",A2)").'));
    });
  });

  group('update rows', () {
    test('empty cells keep the current values', () {
      var planned = planUpdate({'Stock': '9'});
      var row = planned.row;
      expect(row.action, ProductImportAction.update);
      expect(row.changes, [ProductImportField.stock]);
      expect(planned.ids, isEmpty);
      var draft = row.draft!;
      expect(draft.stock, 9);
      expect(draft.title, 'Blue Shirt');
      expect(draft.categoryId, 'shirts');
      expect(draft.price, 1499);
      expect(draft.discountedPrice, 999);
      expect(draft.sizes, ['S', 'M']);
      expect(draft.colors.single.title, 'Blue');
      expect(draft.images, ['https://example.com/blue.jpg']);
      expect(draft.description, 'Oxford cotton shirt.');
      expect(draft.salesNumber, 12);
      expect(draft.createdDate, Timestamp.fromDate(DateTime(2026, 9, 1)));
      expect(draft.sku, 'BF-001');
    });

    test('a row repeating the current values is unchanged', () {
      var planned = planUpdate({
        'Title': ' Blue   Shirt ',
        'Category': 'SHIRTS',
        'Gender': 'male',
        'Price': '₹1,499.00',
        'Discounted price': '999',
        'Stock': '5',
        'Sizes': 'S, M, s',
        'Colors': 'blue',
        'Image URLs': 'https://example.com/blue.jpg',
        'Description': 'Oxford cotton shirt.',
        'Hidden': 'FALSE',
      });
      var row = planned.row;
      expect(row.action, ProductImportAction.unchanged, reason: row.errors.map((e) => e.message).join('\n'));
      expect(row.changes, isEmpty);
      expect(row.draft, isNotNull);
      expect(row.isImportable, isFalse);
      expect(planned.plan.unchangedCount, 1);
      expect(planned.plan.canImport, isFalse);
    });

    test('changes lists every column whose value really differs', () {
      var row = planUpdate({
        'Title': 'Blue Oxford Shirt',
        'Category': 'jeans',
        'Gender': 'Women',
        'Price': '1599',
        'Discounted price': '0',
        'Stock': '0',
        'Sizes': 'M, S',
        'Colors': 'Blue #2563EA',
        'Image URLs': 'https://example.com/blue.jpg https://example.com/blue-2.jpg',
        'Description': 'New text',
        'Hidden': 'Yes',
      }).row;
      expect(row.action, ProductImportAction.update, reason: row.errors.map((e) => e.message).join('\n'));
      expect(row.changes, [
        ProductImportField.title,
        ProductImportField.category,
        ProductImportField.gender,
        ProductImportField.price,
        ProductImportField.discountedPrice,
        ProductImportField.stock,
        ProductImportField.sizes,
        ProductImportField.colors,
        ProductImportField.images,
        ProductImportField.description,
        ProductImportField.hidden,
      ]);
      expect(row.draft!.archived, isTrue);
      expect(row.draft!.stock, 0);
      expect(row.title, 'Blue Oxford Shirt');
    });

    test('a lower price that is below the current discounted price is explained', () {
      var row = planUpdate({'Price': '899'}).row;
      expectInvalid(row, ProductImportField.discountedPrice,
        'The current discounted price 999 is not lower than the new price 899. '
          'Enter a lower discounted price, or 0 for no discount.');
      expect(planUpdate({'Price': '899', 'Discounted price': '0'}).row.action, ProductImportAction.update);
    });

    test('a current value that is not valid asks for the column', () {
      // A product without photos is valid (photos are optional).
      var noPhotos = product(images: const []);
      expect(planUpdate({'Price': '1599'}, products: [noPhotos]).row.action, ProductImportAction.update);

      var free = product(price: 0, discountedPrice: 0);
      expectInvalid(planUpdate({'Stock': '3'}, products: [free]).row, ProductImportField.price,
        "Price must be greater than 0. Fill in Price: the product's current value is not valid.");
    });

    test('hidden products can be shown again and stock tracking is kept', () {
      var hiddenProduct = product(archived: true, stock: null);
      var row = planUpdate({'Hidden': 'no'}, products: [hiddenProduct]).row;
      expect(row.action, ProductImportAction.update);
      expect(row.changes, [ProductImportField.hidden]);
      expect(row.draft!.archived, isFalse);
      expect(row.draft!.stock, isNull);
    });
  });

  group('values', () {
    test('category by id or title, ignoring case and spaces', () {
      expect(planOne({'Category': 'jeans'}).row.draft!.categoryId, 'jeans');
      expect(planOne({'Category': '  t-SHIRTS '}).row.draft!.categoryId, 't-shirts');
      expect(planOne({'Category': 'Shirts'}).row.draft!.categoryId, 'shirts');
    });

    test('an unknown category lists the categories', () {
      expectInvalid(planOne({'Category': 'Tshirts'}).row, ProductImportField.category,
        'Category "Tshirts" not found. Use one of: Jeans, Shirts, T-Shirts.');

      var many = [for (var i = 1; i <= 10; i++) CategoryEntity(categoryId: 'c$i', title: 'Cat $i', image: '')];
      expectInvalid(planOne({'Category': 'Shoes'}, categoryList: many).row, ProductImportField.category,
        'Category "Shoes" not found. Use one of: Cat 1, Cat 2, Cat 3, Cat 4, Cat 5, Cat 6, Cat 7, Cat 8, ….');

      expectInvalid(planOne({'Category': 'Shoes'}, categoryList: const []).row, ProductImportField.category,
        'Category "Shoes" not found. Add the category in the Categories section first.');
    });

    test('a category title shared by several categories asks for the id', () {
      var twins = [
        CategoryEntity(categoryId: 'summer-sale', title: 'Summer Sale', image: ''),
        CategoryEntity(categoryId: 'summer-sale-2', title: 'Summer  sale', image: ''),
      ];
      expectInvalid(planOne({'Category': 'summer sale'}, categoryList: twins).row, ProductImportField.category,
        'Category "summer sale" matches 2 categories. Enter the category id instead: summer-sale, summer-sale-2.');
      expect(planOne({'Category': 'summer-sale-2'}, categoryList: twins).row.draft!.categoryId, 'summer-sale-2');
    });

    test('gender variants', () {
      for (var value in ['Men', 'men', 'MAN', 'Male', 'm', '1', "Men's"]) {
        expect(planOne({'Gender': value}).row.draft?.gender, 1, reason: value);
      }
      for (var value in ['Women', 'woman', 'FEMALE', 'f', 'W', 'Ladies', '2', "Women's"]) {
        expect(planOne({'Gender': value}).row.draft?.gender, 2, reason: value);
      }
      var others = {
        3: ['Unisex', 'UNISEX', 'both', '3'],
        4: ['Boys', 'boy', '4'],
        5: ['Girls', 'GIRL', '5'],
        6: ['Kids', 'children', 'Baby', 'infant', '6'],
      };
      others.forEach((code, values) {
        for (var value in values) {
          expect(planOne({'Gender': value}).row.draft?.gender, code, reason: value);
        }
      });
      for (var value in ['Gents', 'MENS']) {
        expect(planOne({'Gender': value}).row.draft?.gender, 1, reason: value);
      }
      expectInvalid(planOne({'Gender': 'Uniform'}).row, ProductImportField.gender,
        'Gender "Uniform" is not valid. Enter Men, Women, Unisex, Boys, Girls or Kids.');
      expectInvalid(planOne({'Gender': '7'}).row, ProductImportField.gender,
        'Gender "7" is not valid. Enter Men, Women, Unisex, Boys, Girls or Kids.');
    });

    test('prices with the rupee sign, Rs, INR, /- and thousands separators', () {
      var cases = {
        '799': 799,
        '₹1,299.50': 1299.5,
        '₹ 1,299': 1299,
        'Rs. 799': 799,
        'Rs 799/-': 799,
        'rs.1,49,999': 149999,
        'INR 2,500': 2500,
        '799 INR': 799,
        '1299.00': 1299,
        '1,00,00,000': 10000000,
      };
      cases.forEach((text, value) {
        var row = planOne({'Price': text, 'Discounted price': ''}).row;
        expect(row.draft?.price, value, reason: '$text: ${row.errors.map((e) => e.message)}');
      });
    });

    test('invalid prices', () {
      for (var text in ['abc', '12,5', '₹', '1.299,50', '799 rupees']) {
        expectInvalid(planOne({'Price': text}).row, ProductImportField.price,
          'Price "$text" is not a number. Enter the amount in rupees, e.g. 799 or 1299.50.');
      }
      expectInvalid(planOne({'Price': '0', 'Discounted price': ''}).row, ProductImportField.price,
        'Price 0 is not valid. Price must be greater than 0.');
      expectInvalid(planOne({'Price': '-5', 'Discounted price': ''}).row, ProductImportField.price,
        'Price -5 is not valid. Price must be greater than 0.');
      expectInvalid(planOne({'Price': '20000000', 'Discounted price': ''}).row, ProductImportField.price,
        'Price 20000000 is not valid. Price is too high.');
    });

    test('a decimal comma or more than 2 decimals is refused, not misread', () {
      // European notation: "149,50" must not become 14950, nor "1,49" 149.
      for (var text in ['149,50', '1,49', '₹ 1.299,50']) {
        expectInvalid(planOne({'Price': text, 'Discounted price': ''}).row, ProductImportField.price,
          'Price "$text" is not a number. Enter the amount in rupees, e.g. 799 or 1299.50.');
      }
      // "1.499" written for 1,499 must not be saved as ₹1.50.
      expectInvalid(planOne({'Price': '1.499', 'Discounted price': ''}).row, ProductImportField.price,
        'Price "1.499" has more than 2 decimals. Enter rupees and paise, e.g. 1499 or 1499.50 (the dot is the '
        'decimal point).');
      expectInvalid(planOne({'Discounted price': 'Rs. 599.999'}).row, ProductImportField.discountedPrice,
        'Discounted price "Rs. 599.999" has more than 2 decimals. Enter rupees and paise, e.g. 599 or 599.50 '
        '(the dot is the decimal point).');
      expect(planOne({'Price': 'Rs. 1,299.5', 'Discounted price': ''}).row.draft?.price, 1299.5);
      expect(planOne({'Price': '₹1,49,999.00', 'Discounted price': ''}).row.draft?.price, 149999);
    });

    test('discounted price: empty or 0 means no discount, it must be lower than the price', () {
      expect(planOne({'Discounted price': ''}).row.draft!.discountedPrice, 0);
      expect(planOne({'Discounted price': '0'}).row.draft!.discountedPrice, 0);
      expect(planOne({'Discounted price': 'Rs 499'}).row.draft!.discountedPrice, 499);
      expectInvalid(planOne({'Discounted price': '799'}).row, ProductImportField.discountedPrice,
        'Discounted price 799 must be lower than the price 799. Use 0 for no discount.');
      expectInvalid(planOne({'Discounted price': '-1'}).row, ProductImportField.discountedPrice,
        'Discounted price cannot be negative. Enter 0 for no discount.');
      expectInvalid(planOne({'Discounted price': 'half'}).row, ProductImportField.discountedPrice,
        'Discounted price "half" is not a number. Enter the sale price in rupees, e.g. 599, or 0 for no discount.');
    });

    test('a percentage is refused as a price: a 50% cell must not become ₹0.50', () {
      expectInvalid(planOne({'Discounted price': '50%'}).row, ProductImportField.discountedPrice,
        'Discounted price "50%" is a percentage. Enter the sale price in rupees, e.g. 599.');
      expectInvalid(planOne({'Price': '7.5%', 'Discounted price': ''}).row, ProductImportField.price,
        'Price "7.5%" is a percentage. Enter the price in rupees, e.g. 799.');
      expectInvalid(planUpdate({'Discounted price': '30 %'}).row, ProductImportField.discountedPrice,
        'Discounted price "30 %" is a percentage. Enter the sale price in rupees, e.g. 599.');
    });

    test('stock is a whole number of at least 0, empty means not tracked', () {
      expect(planOne({'Stock': ''}).row.draft!.stock, isNull);
      expect(planOne({'Stock': '0'}).row.draft!.stock, 0);
      expect(planOne({'Stock': '25.0'}).row.draft!.stock, 25);
      expect(planOne({'Stock': '25.00'}).row.draft!.stock, 25);
      expect(planOne({'Stock': '1,000'}).row.draft!.stock, 1000);
      expectInvalid(planOne({'Stock': '2.5'}).row, ProductImportField.stock,
        'Stock "2.5" is not a whole number. Enter whole units, e.g. 25.');
      expectInvalid(planOne({'Stock': '-3'}).row, ProductImportField.stock,
        'Stock "-3" cannot be negative. Enter 0 or more.');
      expectInvalid(planOne({'Stock': 'many'}).row, ProductImportField.stock,
        'Stock "many" is not a number. Enter the units in stock, e.g. 25.');
    });

    test('stock with 3 decimals is refused, not misread: "1.000" may be 1,000 written with a dot', () {
      for (var text in ['1.000', '12.000', '2.500', '0.000']) {
        expectInvalid(planOne({'Stock': text}).row, ProductImportField.stock,
          'Stock "$text" is unclear. Enter whole units without separators or decimals, e.g. 1000 or 1.');
      }
      expectInvalid(planUpdate({'Stock': '1.000'}).row, ProductImportField.stock, startsWith('Stock "1.000" is unclear.'));
    });

    test('sizes are split on commas, semicolons and new lines, duplicates dropped', () {
      expect(planOne({'Sizes': 'S, M; L\nXL,, m'}).row.draft!.sizes, ['S', 'M', 'L', 'XL']);
      expect(planOne({'Sizes': '28'}).row.draft!.sizes, ['28']);
      expectInvalid(planOne({'Sizes': ', ;'}).row, ProductImportField.sizes,
        'Sizes ", ;" has no sizes. Enter sizes separated by commas, e.g. S, M, L.');
      var many = [for (var i = 1; i <= 21; i++) 'S$i'].join(', ');
      expectInvalid(planOne({'Sizes': many}).row, ProductImportField.sizes, 'Use at most 20 sizes. This row has 21.');
    });

    test('colors: known names, hex codes and their canonical spelling', () {
      var colors = planOne({
        'Colors': 'black, NAVY; Mint #98FF98\nSky blue (#87ceeb), #ff0000, gray, OFF-WHITE, Black',
      }).row.draft!.colors;
      expect(colors.map((c) => c.title), ['Black', 'Navy', 'Mint', 'Sky blue', '#FF0000', 'Grey', 'Off White']);
      expect(colors[0].rgb, [0, 0, 0]);
      expect(colors[1].rgb, [30, 58, 138]);
      expect(colors[2].rgb, [152, 255, 152]);
      expect(colors[3].rgb, [135, 206, 235]);
      expect(colors[4].rgb, [255, 0, 0]);
      expect(colors[5].rgb, [107, 114, 128]);
      expect(colors[6].rgb, [250, 249, 246]);
      expect(planOne({'Colors': 'Teal, Maroon'}).row.draft!.colors.map((c) => c.rgb), [[0, 128, 128], [128, 0, 0]]);
    });

    test('unknown color names and invalid hex codes are refused', () {
      expectInvalid(planOne({'Colors': 'Black, Bluish'}).row, ProductImportField.colors,
        'Color "Bluish" is not a known color name. Add a hex code, e.g. "Bluish #3B82F6", or use a name from the color list in the template.');
      expectInvalid(planOne({'Colors': 'Red #GG0000'}).row, ProductImportField.colors,
        'Color "Red #GG0000" has an invalid hex code. Use # and 6 digits or letters A-F, e.g. "Mint #98FF98".');
      var nine = 'Black, White, Red, Blue, Navy, Green, Yellow, Pink, Purple';
      expectInvalid(planOne({'Colors': nine}).row, ProductImportField.colors, 'Use at most 8 colors. This row has 9.');
    });

    test('image links: separators, a comma inside a link, duplicates', () {
      var images = planOne({
        'Image URLs': 'https://cdn.example.com/w_600,h_600/tee.jpg,https://example.com/b.jpg; https://example.com/c.jpg\n'
          'https://example.com/d.jpg https://example.com/b.jpg',
      }).row.draft!.images;
      expect(images, [
        'https://cdn.example.com/w_600,h_600/tee.jpg',
        'https://example.com/b.jpg',
        'https://example.com/c.jpg',
        'https://example.com/d.jpg',
      ]);
    });

    test('a capitalised https scheme is saved in lower case, so the store can load the image', () {
      var images = planOne({
        'Image URLs': 'Https://cdn.example.com/tee.jpg, HTTPS://cdn.example.com/Tee-2.JPG\nhttps://cdn.example.com/tee.jpg',
      }).row.draft!.images;
      expect(images, ['https://cdn.example.com/tee.jpg', 'https://cdn.example.com/Tee-2.JPG']);

      // Repeating the current link with a capitalised scheme changes nothing.
      var row = planUpdate({'Image URLs': 'HTTPS://example.com/blue.jpg'}).row;
      expect(row.action, ProductImportAction.unchanged);
      expect(row.draft!.images, ['https://example.com/blue.jpg']);
    });

    test('http and other non-https links are refused', () {
      expectInvalid(planOne({'Image URLs': 'http://example.com/a.jpg'}).row, ProductImportField.images,
        'Image link "http://example.com/a.jpg" starts with http://. Use its https:// address: phones only show images from secure links.');
      expectInvalid(planOne({'Image URLs': 'www.example.com/a.jpg'}).row, ProductImportField.images,
        'Image link "www.example.com/a.jpg" must start with https://.');
      var nine = [for (var i = 1; i <= 9; i++) 'https://example.com/$i.jpg'].join(', ');
      expectInvalid(planOne({'Image URLs': nine}).row, ProductImportField.images, 'Use at most 8 images. This row has 9.');
    });

    test('Google Drive page links are a warning, not an error', () {
      var row = planOne({'Image URLs': 'https://drive.google.com/file/d/1AbC/view?usp=sharing'}).row;
      expectCreate(row);
      expect(row.warnings.single.field, ProductImportField.images);
      expect(row.warnings.single.message, contains('opens a sharing page, not the image itself'));
      expect(planOne({'Image URLs': 'https://drive.google.com/open?id=1AbC'}).row.warnings, hasLength(1));
      expect(planOne({}).row.warnings, isEmpty);
      expect(planOne({}).plan.warningCount, 0);
    });

    test('hidden values', () {
      for (var value in ['Yes', 'y', 'TRUE', '1']) {
        expect(planOne({'Hidden': value}).row.draft!.archived, isTrue, reason: value);
      }
      for (var value in ['No', 'n', 'FALSE', '0', '']) {
        expect(planOne({'Hidden': value}).row.draft!.archived, isFalse, reason: value);
      }
      expectInvalid(planOne({'Hidden': 'maybe'}).row, ProductImportField.hidden,
        'Hidden "maybe" is not valid. Enter Yes to hide the product or No to show it.');
    });

    test('formula cells ask for the value', () {
      var row = planOne({'Price': '=B2*2', 'Title': '=UPPER(A2)'}).row;
      expectInvalid(row, ProductImportField.price,
        'Price has a formula ("=B2*2"). Type the value instead, or copy the column and paste it back with Paste special > Values only.');
      expect(errorsOn(row, ProductImportField.title).single, startsWith('Title has a formula ("=UPPER(A2)").'));
    });

    test('title spaces are collapsed; validator limits are reported on their columns', () {
      expect(planOne({'Title': ' Cotton \n Crew  Tee '}).row.draft!.title, 'Cotton Crew Tee');
      expectInvalid(planOne({'Title': 'x' * 121}).row, ProductImportField.title,
        'Keep the title under 120 characters. This one has 121.');
      expectInvalid(planOne({'Description': 'd' * 2001}).row, ProductImportField.description,
        'Keep the description under 2000 characters. This one has 2001.');
      expectInvalid(planOne({'Sizes': 'x' * 33}).row, ProductImportField.sizes, 'Keep each size under 32 characters.');
    });

    test('a new product needs every required column; all problems of a row are listed', () {
      var row = planRows([{'SKU': 'BF-NEW', 'Title': 'New tee', 'Price': 'abc'}]).row;
      expect(row.action, ProductImportAction.invalid);
      expect(errorsOn(row, ProductImportField.category), ['Fill in Category: it is required for a new product.']);
      expect(errorsOn(row, ProductImportField.gender), ['Fill in Gender: it is required for a new product.']);
      expect(errorsOn(row, ProductImportField.sizes), ['Fill in Sizes: it is required for a new product.']);
      expect(errorsOn(row, ProductImportField.colors), ['Fill in Colors: it is required for a new product.']);
      expect(errorsOn(row, ProductImportField.images), isEmpty);
      expect(errorsOn(row, ProductImportField.price), ['Price "abc" is not a number. Enter the amount in rupees, e.g. 799 or 1299.50.']);
      expect(errorsOn(row, ProductImportField.title), isEmpty);
      expect(row.title, 'New tee');
    });

    test('a new row named like an existing product without an SKU gets a duplicate warning', () {
      var legacy = product(id: 'legacy', sku: '', title: 'Cotton Crew  T-Shirt');
      var row = planOne({'Title': 'cotton crew t-shirt'}, products: [legacy]).row;
      expectCreate(row);
      expect(row.warnings.single.field, ProductImportField.title);
      expect(row.warnings.single.message, startsWith('A product named "Cotton Crew  T-Shirt" already exists without an SKU.'));

      // A product with an SKU is never a silent duplicate: it is matched by SKU.
      var withSku = product(id: 'p-9', sku: 'BF-9', title: 'Cotton Crew T-Shirt');
      expect(planOne({}, products: [withSku]).row.warnings, isEmpty);
    });

    test('new rows get their ids in file order, update rows keep theirs', () {
      var planned = planRows([
        {...validRow, 'SKU': 'BF-A'},
        {'SKU': 'BF-001', 'Stock': '1'},
        {...validRow, 'SKU': 'BF-B'},
      ], products: [product()]);
      expect(planned.plan.rows.map((row) => row.draft!.productId), ['new-1', 'p-1', 'new-2']);
      expect(planned.plan.rows.map((row) => row.action), [
        ProductImportAction.create,
        ProductImportAction.update,
        ProductImportAction.create,
      ]);
      expect(planned.plan.importableRows.map((row) => row.rowNumber), [2, 3, 4]);
    });
  });

  group('ProductImportValues', () {
    test('parseNumber refuses ambiguous grouping', () {
      expect(ProductImportValues.parseNumber('1,234'), 1234);
      expect(ProductImportValues.parseNumber('12,34,567'), 1234567);
      expect(ProductImportValues.parseNumber('1,2345'), isNull);
      // The last group has 3 digits: a decimal comma is not grouping.
      expect(ProductImportValues.parseNumber('149,50'), isNull);
      expect(ProductImportValues.parseNumber('1,49'), isNull);
      expect(ProductImportValues.parseNumber('1,00,000'), 100000);
      expect(ProductImportValues.parseNumber('₹799'), isNull);
      expect(ProductImportValues.parseNumber('₹799', currency: true), 799);
      expect(ProductImportValues.parseNumber('.5'), 0.5);
      expect(ProductImportValues.parseNumber('1.5E3'), 1500);
    });

    test('decimalPlaces counts the digits after the decimal point', () {
      expect(ProductImportValues.decimalPlaces('799'), 0);
      expect(ProductImportValues.decimalPlaces('1,299.50'), 2);
      expect(ProductImportValues.decimalPlaces('Rs. 799', currency: true), 0);
      expect(ProductImportValues.decimalPlaces('Rs.1,299.5/-', currency: true), 1);
      expect(ProductImportValues.decimalPlaces('1.499'), 3);
      expect(ProductImportValues.decimalPlaces('.5'), 1);
      expect(ProductImportValues.decimalPlaces('1.5E3'), 0);
      expect(ProductImportValues.decimalPlaces('abc'), 0);
    });

    test('color names list starts with the editor presets', () {
      expect(ProductImportColors.names.take(3), ['Black', 'White', 'Red']);
      expect(ProductImportColors.names, containsAll(['Orange', 'Sky Blue', 'Off White', 'Charcoal', 'Magenta']));
      expect(ProductImportColors.find('Gray')!.$1, 'Grey');
      expect(ProductImportColors.find('light gray')!.$1, 'Light Grey');
      expect(ProductImportColors.find('skyblue')!.$1, 'Sky Blue');
      expect(ProductImportColors.find('Bluish'), isNull);
    });

    test('share pages', () {
      expect(ProductImportValues.isSharePage('https://drive.google.com/file/d/abc/view'), isTrue);
      expect(ProductImportValues.isSharePage('https://drive.google.com/open?id=abc'), isTrue);
      expect(ProductImportValues.isSharePage('https://photos.app.goo.gl/abc'), isTrue);
      expect(ProductImportValues.isSharePage('https://www.dropbox.com/s/abc/tee.jpg?dl=0'), isTrue);
      expect(ProductImportValues.isSharePage('https://www.dropbox.com/s/abc/tee.jpg?raw=1'), isFalse);
      expect(ProductImportValues.isSharePage('https://lh3.googleusercontent.com/abc=w600'), isFalse);
      expect(ProductImportValues.isSharePage('https://example.com/tee.jpg'), isFalse);
    });
  });
}
