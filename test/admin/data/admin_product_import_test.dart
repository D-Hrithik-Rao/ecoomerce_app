import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/models/admin_product_model.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/cloudinary_uploader.dart';
import 'package:babli_fashion/data/product/models/product.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_planner.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/admin/usecases/product_import_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_storage_mocks/firebase_storage_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late AdminProductRepositoryImpl repository;

  CollectionReference<Map<String, dynamic>> products() => firestore.collection('Businesses/babli/Products');

  Future<Map<String, dynamic>?> productData(String id) async => (await products().doc(id).get()).data();

  AdminProductRepositoryImpl repositoryFor(FakeFirebaseFirestore store, {bool signedIn = true}) {
    return AdminProductRepositoryImpl(
      firestore: store,
      auth: signedIn ? signedInAdmin() : signedOut(),
      storage: MockFirebaseStorage(),
      imageHost: const CloudinaryUploader.disabled(),
    );
  }

  /// A create row as the planner makes it (the SKU is normalised by the
  /// repository again).
  ProductImportRow createRow(int rowNumber, String id, String sku, {String title = 'Cotton Tee'}) {
    var draft = ProductDraft.empty(id).copyWith(
      title: title,
      categoryId: 'men',
      gender: 1,
      price: 799,
      discountedPrice: 0,
      sizes: const ['S', 'M'],
      colors: [ProductColorEntity(title: 'Black', rgb: [0, 0, 0])],
      images: ['https://example.com/$id.jpg'],
      salesNumber: 7,
      stock: () => 3,
      sku: sku,
    );
    return ProductImportRow(
      rowNumber: rowNumber,
      sku: sku.toUpperCase().replaceAll(' ', ''),
      title: title,
      action: ProductImportAction.create,
      draft: draft,
    );
  }

  /// Rows planned from [rows] (maps keyed by column header) against the
  /// products currently in the fake database.
  Future<ProductImportPlan> planFromStore(List<Map<String, String>> rows) async {
    var headers = [for (var column in ProductImportColumns.all) column.header];
    var current = valueOf(await repository.getProducts());
    return ProductImportPlanner.plan(
      table: SpreadsheetTable(
        sheetName: 'Products',
        headerRowNumber: 1,
        headers: headers,
        rows: [
          for (var i = 0; i < rows.length; i++)
            SpreadsheetRow(rowNumber: i + 2, cells: [for (var header in headers) rows[i][header] ?? '']),
        ],
      ),
      fileName: 'products.xlsx',
      context: ProductImportContext(
        categories: [CategoryEntity(categoryId: 'men', title: 'Men', image: '')],
        products: current,
      ),
      updateExisting: true,
      newProductId: repository.newProductId,
    );
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = repositoryFor(firestore);
  });

  test('new products are saved with the admin stamp, the normalised SKU, no sales and file order', () async {
    var result = valueOf(await repository.importProducts([
      createRow(2, 'new-a', 'bf a1'),
      createRow(3, 'new-b', 'BF-B2', title: 'Linen Shirt'),
      createRow(4, 'new-c', 'bf-c3'),
    ]));

    expect(result.created, 3);
    expect(result.updated, 0);
    expect(result.failed, 0);
    expect(result.outcomes.map((o) => o.rowNumber), [2, 3, 4]);
    expect(result.outcomes.map((o) => o.productId), ['new-a', 'new-b', 'new-c']);
    expect(result.outcomes.map((o) => o.sku), ['BFA1', 'BF-B2', 'BF-C3']);
    expect(result.outcomes[1].title, 'Linen Shirt');
    expect(result.outcomes.every((o) => o.action == ProductImportAction.create), isTrue);

    var raw = (await productData('new-a'))!;
    expect(raw.keys.toSet(), {
      'productId', 'title', 'categoryId', 'gender', 'price', 'discountedPrice', 'salesNumber',
      'createdDate', 'images', 'sizes', 'colors', 'stock', 'archived', 'description', 'sku',
      'subcategoryId', 'tryOnImage', 'updatedAt', 'updatedBy',
    });
    expect(raw['sku'], 'BFA1');
    expect(raw['salesNumber'], 0);
    expect(raw['price'], isA<double>());
    expect(raw['stock'], 3);
    expect(raw['updatedBy'], adminUid);
    expect(raw['updatedAt'], isA<Timestamp>());
    expect(ProductModel.fromMap(raw).toEntity().sku, 'BFA1');

    // Newest first keeps the file order.
    var dates = [
      for (var id in ['new-a', 'new-b', 'new-c']) ((await productData(id))!['createdDate'] as Timestamp),
    ];
    expect(dates[0].compareTo(dates[1]), greaterThan(0));
    expect(dates[1].compareTo(dates[2]), greaterThan(0));
    var listed = AdminProductModel.parseAll((await products().get()).docs);
    expect(listed.map((product) => product.productId), ['new-a', 'new-b', 'new-c']);
  });

  test('update rows write only the changed fields and keep everything else', () async {
    await products().doc('p1').set(productDoc('p1', title: 'Blue Shirt', extra: {
      'sku': 'BF-001',
      'stock': 4,
      'legacyNote': 'keep me',
      'description': 'Oxford cotton.',
    }));
    var plan = await planFromStore([
      {'SKU': 'bf-001', 'Price': '1599', 'Hidden': 'yes'},
    ]);
    var row = plan.rows.single;
    expect(row.action, ProductImportAction.update, reason: row.errors.map((e) => e.message).join());
    expect(row.changes, [ProductImportField.price, ProductImportField.hidden]);

    // An order lowers the stock between the preview and the import.
    await products().doc('p1').update({'stock': 3});

    var result = valueOf(await repository.importProducts(plan.importableRows));
    expect(result.updated, 1);
    expect(result.outcomes.single.productId, 'p1');
    expect(result.outcomes.single.action, ProductImportAction.update);

    var raw = (await productData('p1'))!;
    expect(raw['price'], 1599.0);
    expect(raw['price'], isA<double>());
    expect(raw['archived'], isTrue);
    expect(raw['stock'], 3);
    expect(raw['legacyNote'], 'keep me');
    expect(raw['title'], 'Blue Shirt');
    expect(raw['description'], 'Oxford cotton.');
    expect(raw['sku'], 'BF-001');
    expect(raw['productId'], 'p1');
    expect(raw['createdDate'], Timestamp.fromDate(DateTime(2026, 10, 1)));
    expect(raw['updatedBy'], adminUid);
    expect(raw['updatedAt'], isA<Timestamp>());
  });

  test('a whole file: planned and imported, new and existing products mixed', () async {
    await products().doc('p1').set(productDoc('p1', extra: {'sku': 'BF-001'}));
    var plan = await planFromStore([
      {
        'SKU': 'BF-100', 'Title': 'Kurta', 'Category': 'Men', 'Gender': 'Men', 'Price': '₹1,299', 'Sizes': 'M, L',
        'Colors': 'Maroon', 'Image URLs': 'https://example.com/kurta.jpg',
      },
      {'SKU': 'BF-001', 'Stock': '12'},
      {'SKU': 'BF-001X', 'Title': 'Incomplete'},
    ]);
    expect(plan.rows.map((row) => row.action), [
      ProductImportAction.create,
      ProductImportAction.update,
      ProductImportAction.invalid,
    ]);

    var result = valueOf(await repository.importProducts(plan.rows));
    expect(result.outcomes.map((o) => o.rowNumber), [2, 3]);
    expect(result.created, 1);
    expect(result.updated, 1);

    var created = valueOf(await repository.getProducts()).firstWhere((product) => product.sku == 'BF-100');
    expect(created.title, 'Kurta');
    expect(created.price, 1299);
    expect(created.colors.single.title, 'Maroon');
    expect(created.salesNumber, 0);
    expect((await productData('p1'))!['stock'], 12);
  });

  test('rows are written in chunks of 50 with progress after every chunk', () async {
    var progress = <(int, int)>[];
    var rows = [for (var i = 0; i < 120; i++) createRow(i + 2, 'bulk-$i', 'BF-BULK-$i')];

    var result = valueOf(await repository.importProducts(rows, onProgress: (done, total) => progress.add((done, total))));

    expect(AdminProductRepositoryImpl.importChunkSize, 50);
    expect(progress, [(50, 120), (100, 120), (120, 120)]);
    expect(result.created, 120);
    expect(result.outcomes.map((o) => o.rowNumber), [for (var i = 0; i < 120; i++) i + 2]);
    expect((await products().get()).docs, hasLength(120));
  });

  test('SKUs are checked again before writing: nothing added or changed meanwhile is duplicated or overwritten', () async {
    await products().doc('p1').set(productDoc('p1', title: 'Blue Shirt', extra: {'sku': 'BF-001'}));
    await products().doc('p2').set(productDoc('p2', title: 'Green Shirt', extra: {'sku': 'BF-002'}));
    await products().doc('p3').set(productDoc('p3', title: 'Red Shirt', extra: {'sku': 'BF-003'}));
    var plan = await planFromStore([
      {'SKU': 'BF-001', 'Stock': '1'},
      {'SKU': 'BF-002', 'Stock': '2'},
      {'SKU': 'BF-003', 'Stock': '3'},
      {
        'SKU': 'BF-NEW', 'Title': 'New Tee', 'Category': 'men', 'Gender': 'Men', 'Price': '799', 'Sizes': 'M',
        'Colors': 'Black', 'Image URLs': 'https://example.com/new.jpg',
      },
      {
        'SKU': 'BF-FINE', 'Title': 'Fine Tee', 'Category': 'men', 'Gender': 'Men', 'Price': '799', 'Sizes': 'M',
        'Colors': 'Black', 'Image URLs': 'https://example.com/fine.jpg',
      },
    ]);
    expect(plan.importableRows, hasLength(5));

    // Meanwhile, in another session:
    await products().doc('p1').update({'sku': 'BF-001-OLD'});
    await products().doc('p2').delete();
    await products().doc('p9').set(productDoc('p9', title: 'Copy of Red Shirt', extra: {'sku': 'BF-003'}));
    await products().doc('other').set(productDoc('other', title: 'Other Tee', extra: {'sku': 'BF-NEW'}));

    var result = valueOf(await repository.importProducts(plan.importableRows));
    var errors = result.outcomes.map((o) => o.error).toList();
    expect(errors[0], 'This product was deleted or its SKU was changed after the preview. Refresh the products and upload this row again.');
    expect(errors[1], errors[0]);
    expect(errors[2], 'SKU "BF-003" now belongs to "Copy of Red Shirt", saved after the preview. This row was not imported: check it and upload it again.');
    expect(errors[3], 'SKU "BF-NEW" now belongs to "Other Tee", saved after the preview. This row was not imported: check it and upload it again.');
    expect(errors[4], isNull);
    expect(result.failed, 4);
    expect(result.created, 1);

    expect((await productData('p1'))!.containsKey('stock'), isFalse);
    expect((await products().doc('p2').get()).exists, isFalse);
    expect((await productData('p3'))!.containsKey('stock'), isFalse);
    var newSku = await products().where('sku', isEqualTo: 'BF-NEW').get();
    expect(newSku.docs.map((doc) => doc.id), ['other']);
  });

  test('a batch refused because of one row is retried row by row', () async {
    var guarded = FakeFirebaseFirestore(securityRules: '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /Businesses/{bid}/Products/{productId} {
      allow read: if true;
      allow write: if productId != 'poison';
    }
  }
}''');
    var guardedRepository = repositoryFor(guarded);
    var progress = <int>[];

    var result = valueOf(await guardedRepository.importProducts([
      createRow(2, 'good-1', 'BF-G1'),
      createRow(3, 'poison', 'BF-P'),
      createRow(4, 'good-2', 'BF-G2'),
    ], onProgress: (done, total) => progress.add(done)));

    expect(result.outcomes.map((o) => o.succeeded), [true, false, true]);
    expect(result.failures.single.rowNumber, 3);
    expect(result.failures.single.error, AdminErrorMessages.generic);
    expect(progress, [3]);
    expect((await guarded.collection('Businesses/babli/Products').doc('good-1').get()).exists, isTrue);
    expect((await guarded.collection('Businesses/babli/Products').doc('good-2').get()).exists, isTrue);
    expect((await guarded.collection('Businesses/babli/Products').doc('poison').get()).exists, isFalse);
  });

  test('offline: the SKUs cannot be checked on the server, so nothing is written and the import stops', () async {
    // The offline copy would answer the SKU check with whatever this device
    // last saw, so a product saved elsewhere could get the same SKU.
    var offline = OfflineFirestore();
    var offlineRepository = repositoryFor(offline);
    var rows = [for (var i = 0; i < 60; i++) createRow(i + 2, 'offline-$i', 'BF-OFF-$i')];

    var result = valueOf(await offlineRepository.importProducts(rows));

    expect(result.failed, 60);
    expect(result.outcomes.take(50).map((o) => o.error).toSet(), {AdminErrorMessages.unavailable});
    expect(result.outcomes.skip(50).map((o) => o.error), everyElement(startsWith('Not imported: Firebase stopped responding.')));
    expect(offline.serverReads, 1);
    expect((await offline.collection('Businesses/babli/Products').get()).docs, isEmpty);
  });

  test('the preview plans against the products on the server; the catalog list may use the offline copy', () async {
    var offline = OfflineFirestore();
    await offline.collection('Businesses/babli/Products').doc('p1').set(productDoc('p1', extra: {'sku': 'BF-001'}));
    var offlineRepository = repositoryFor(offline);

    expect(errorOf(await offlineRepository.getProductsFromServer()), AdminErrorMessages.unavailable);
    expect(valueOf(await offlineRepository.getProducts()).single.sku, 'BF-001');

    sl.registerSingleton<AdminProductRepository>(offlineRepository);
    addTearDown(sl.reset);
    expect(errorOf(await LoadProductImportContextUseCase().call()), AdminErrorMessages.unavailable);

    // Online both reads list the same products.
    await products().doc('p2').set(productDoc('p2', extra: {'sku': 'BF-002'}));
    expect(valueOf(await repository.getProductsFromServer()).single.sku, 'BF-002');
  });

  test('signed out: nothing is written', () async {
    var signedOutRepository = repositoryFor(firestore, signedIn: false);
    expect(
      errorOf(await signedOutRepository.importProducts([createRow(2, 'new-a', 'BF-A')])),
      AdminErrorMessages.sessionExpired,
    );
    expect((await products().get()).docs, isEmpty);
  });

  test('rows that cannot be imported are skipped, invalid drafts fail without writing', () async {
    var unchanged = ProductImportRow(
      rowNumber: 2,
      sku: 'BF-001',
      title: 'Blue Shirt',
      action: ProductImportAction.unchanged,
      draft: createRow(2, 'p1', 'BF-001').draft,
    );
    const invalid = ProductImportRow(rowNumber: 3, sku: '', title: '', action: ProductImportAction.invalid);
    var noSizes = createRow(4, 'no-sizes', 'BF-NOSIZE');
    var broken = ProductImportRow(
      rowNumber: 4,
      sku: noSizes.sku,
      title: noSizes.title,
      action: ProductImportAction.create,
      draft: noSizes.draft!.copyWith(sizes: const []),
    );

    var result = valueOf(await repository.importProducts([unchanged, invalid, broken, createRow(5, 'ok', 'BF-OK')]));
    expect(result.outcomes.map((o) => o.rowNumber), [4, 5]);
    expect(result.outcomes.first.error, 'Add at least one size.');
    expect(result.created, 1);
    expect((await products().get()).docs.map((doc) => doc.id), ['ok']);

    expect(valueOf(await repository.importProducts(const [])).outcomes, isEmpty);
  });

  test('the same SKU twice in one import: the second row fails', () async {
    var result = valueOf(await repository.importProducts([
      createRow(2, 'first', 'BF-TWIN'),
      createRow(3, 'second', 'bf-twin'),
    ]));
    expect(result.outcomes.map((o) => o.succeeded), [true, false]);
    expect(result.outcomes[1].error, 'SKU "BF-TWIN" is in more than one row of this import. Use each SKU in one row only.');
  });

  test('a create row saved by an earlier attempt is written again without a conflict', () async {
    var row = createRow(2, 'retry-1', 'BF-RETRY');
    valueOf(await repository.importProducts([row]));
    var again = valueOf(await repository.importProducts([row]));
    expect(again.outcomes.single.succeeded, isTrue);
    expect((await products().get()).docs, hasLength(1));
  });

  test('imported products parse in the store like products saved in the editor', () async {
    valueOf(await repository.importProducts([createRow(2, 'store-1', 'BF-STORE')]));
    ProductEntity product = valueOf(await repository.getProducts()).single;
    expect(product.productId, 'store-1');
    expect(product.sku, 'BF-STORE');
    expect(product.images, ['https://example.com/store-1.jpg']);
  });
}
