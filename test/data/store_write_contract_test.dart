import 'dart:convert';
import 'dart:io';

import 'package:babli_fashion/core/configs/app_flags.dart';
import 'package:babli_fashion/data/admin/repository/admin_order_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_user_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/product_import_mapping_repository_impl.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/data/business/repository/admin_settings_repository_impl.dart';
import 'package:babli_fashion/data/order/models/add_to_cart_req.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/data/product/source/product_firebase_service.dart';
import 'package:babli_fashion/data/super_admin/firestore_super_admin_repository.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/business/entities/integration.dart';
import 'package:babli_fashion/domain/business/entities/store_settings.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_fees.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// The store app's client writes must be exactly the ones in
/// test/fixtures/rules/store_writes.json, which
/// firebase_tests/test/firestore.store.test.mjs replays against
/// firestore.rules in the emulator. Each test runs the real Dart code and
/// compares what it stored with its fixture scenario, field by field and
/// with strict int/double types (`gender: 2`, not `2.0`).
void main() {
  final fixture = jsonDecode(File('test/fixtures/rules/store_writes.json').readAsStringSync()) as Map<String, dynamic>;
  final scenarios = (fixture['scenarios'] as Map).cast<String, Map<String, dynamic>>();

  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  MockFirebaseAuth signedIn(String uid) =>
    MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid, email: '$uid@example.com'));

  T right<T>(Either<String, T> result) => result.fold((e) => fail('Expected Right, got Left("$e")'), (v) => v);

  /// Runs [action] and checks the writes of scenario [name].
  Future<void> expectScenario(String name, Future<void> Function() action, {Map<String, String> vars = const {}}) async {
    var scenario = scenarios[name];
    expect(scenario, isNotNull, reason: 'scenario $name is missing from the fixture');
    var writes = (scenario!['writes'] as List).cast<Map<String, dynamic>>();
    var values = {...vars};

    // Before: the documents at fixed paths, the ids in auto-id collections.
    var docsBefore = <String, Map<String, dynamic> ?>{};
    var idsBefore = <String, Set<String>>{};
    for (var write in writes) {
      var path = write['path'] as String;
      if (_isAutoId(path)) {
        var collection = _parent(path);
        idsBefore[collection] = (await db.collection(collection).get()).docs.map((d) => d.id).toSet();
      } else {
        var filled = _fill(path, values);
        docsBefore[filled] = (await db.doc(filled).get()).data();
      }
    }

    await action();
    // fake_cloud_firestore commits transaction writes without awaiting them.
    await Future<void>.delayed(Duration.zero);

    for (var write in writes) {
      var path = write['path'] as String;
      var op = write['op'] as String;
      String where;
      Map<String, dynamic> ? stored;
      Map<String, dynamic> ? before;
      if (_isAutoId(path)) {
        var collection = _parent(path);
        var added = (await db.collection(collection).get()).docs.where((d) => !idsBefore[collection]!.contains(d.id)).toList();
        expect(added, hasLength(1), reason: '$name: one new document in $collection');
        if (path.endsWith('<orderId>')) {
          values['<orderId>'] = added.single.id;
          values['<code>'] = OrderStageFlow.codeFromOrderId(added.single.id);
        }
        if (path.endsWith('<uid>')) values['<uid>'] = added.single.id;
        where = '$name ${added.single.reference.path}';
        stored = added.single.data();
      } else {
        var filled = _fill(path, values);
        where = '$name $filled';
        before = docsBefore[filled];
        stored = (await db.doc(filled).get()).data();
      }

      switch (op) {
        case 'delete':
          expect(stored, isNull, reason: '$where is deleted');
        case 'set':
        case 'add':
          expect(stored, isNotNull, reason: '$where is written');
          _expectValue(stored, write['data'], where, values);
        case 'update':
          expect(before, isNotNull, reason: '$where existed before the update');
          expect(stored, isNotNull, reason: where);
          var data = (write['data'] as Map).cast<String, dynamic>();
          // Exactly the fixture's fields change.
          var changed = {
            for (var key in {...before!.keys, ...stored!.keys})
              if (!_deepEquals(before[key], stored[key]) || before.containsKey(key) != stored.containsKey(key)) key,
          };
          expect(changed.difference(data.keys.toSet()), isEmpty, reason: '$where changes only the fixture fields');
          for (var entry in data.entries) {
            expect(stored.containsKey(entry.key), isTrue, reason: '$where.${entry.key}');
            _expectValue(stored[entry.key], entry.value, '$where.${entry.key}', values);
          }
        default:
          fail('unknown op $op');
      }
    }
  }

  // ------------------------------------------------------------- shoppers

  test('signup writes the profile of the fixture', () async {
    var auth = MockFirebaseAuth();
    var service = AuthFirebaseServiceImpl(firestore: db, auth: auth);
    await expectScenario('signup', () async {
      var request = UserCreationReq(firstName: 'Nora', lastName: 'Shah', email: 'nora@example.com', password: 'secret123')
        ..gender = 2
        ..age = '25-34';
      expect((await service.signup(request)).isRight(), isTrue);
    });
    // The new profile is the signed-in account's.
    expect((await db.doc('Businesses/babli/Users/${auth.currentUser!.uid}').get()).exists, isTrue);
  });

  test('add to bag writes the cart line of the fixture', () async {
    var service = OrderFirebaseServiceImpl(firestore: db, auth: signedIn('alice'));
    await expectScenario('cartAdd', () async {
      var added = await service.addToCart(AddToCartReq(
        productId: 'p2',
        productTitle: 'Denim Jacket',
        productQuantity: 2,
        productColor: 'Blue',
        productSize: 'M',
        productPrice: 999.5,
        totalPrice: 1399,
        productImage: 'https://picsum.photos/seed/p2a/600/600',
        createdDate: '2026-11-07 10:15:30.123456',
      ));
      expect(added.isRight(), isTrue);
    });
  });

  test('the favorite button writes the product snapshot of the fixture', () async {
    var service = ProductFirebaseServiceImpl(firestore: db, auth: signedIn('alice'));
    await expectScenario('favoriteAdd', () async {
      var result = await service.addOrRemoveFavoriteProduct(ProductEntity(
        categoryId: 'men',
        colors: [ProductColorEntity(title: 'Blue', rgb: [33, 97, 190])],
        createdDate: Timestamp.fromDate(DateTime.utc(2026, 10, 4, 10)),
        discountedPrice: 699.5,
        gender: 1,
        images: const ['https://picsum.photos/seed/p2a/600/600'],
        price: 999.5,
        sizes: const ['S', 'M', 'L'],
        productId: 'p2',
        salesNumber: 45,
        title: 'Denim Jacket',
        stock: 3,
        description: 'Blue denim',
        sku: 'SKU-P2',
      ));
      expect(result.getOrElse(() => null), isTrue);
    });
  });

  test('checkout writes the 14-key COD order of the fixture and clears the cart lines', () async {
    for (var id in ['cartLine1', 'cartLine2']) {
      await db.doc('Businesses/babli/Users/alice/Cart/$id').set({'productId': 'p', 'productQuantity': 1});
    }
    var service = OrderFirebaseServiceImpl(firestore: db, auth: signedIn('alice'));
    ProductOrderedEntity line(String productId, String title, int quantity, double total, String id) => ProductOrderedEntity(
      productId: productId,
      productTitle: title,
      productQuantity: quantity,
      productColor: 'Black',
      productSize: 'M',
      productPrice: 999.5,
      totalPrice: total,
      productImage: 'https://picsum.photos/seed/${productId}a/600/600',
      createdDate: '2026-10-20 12:34:56.789012',
      id: id,
    );
    await expectScenario('orderCreate', () async {
      var result = await service.orderRegistration(OrderRegistrationReq(
        products: [line('p1', 'Classic T-Shirt', 2, 1399, 'cartLine1'), line('p2', 'Denim Jacket', 1, 699.5, 'cartLine2')],
        createdDate: '2026-11-07 10:20:00.000123',
        itemCount: 2,
        totalPrice: 2098.5,
        shippingAddress: '12 MG Road, Pune 411001',
        fees: const OrderFees(shippingFee: 49, codCharge: 20),
      ));
      expect(result.isRight(), isTrue, reason: '$result');
    });
  });

  // ---------------------------------------------------------------- admins

  group('admin', () {
    final createdDate = Timestamp.fromDate(DateTime.utc(2026, 10, 4, 10));

    ProductDraft draft({
      required String productId,
      required bool isNew,
      required String title,
      required List<ProductColorEntity> colors,
      required num price,
      required num discountedPrice,
      required List<String> sizes,
      required List<String> images,
      required int salesNumber,
      required int stock,
      required String description,
      required String sku,
      int gender = ProductGender.men,
      String tryOnImage = '',
    }) => ProductDraft(
      productId: productId,
      isNew: isNew,
      title: title,
      categoryId: 'men',
      gender: gender,
      price: price,
      discountedPrice: discountedPrice,
      sizes: sizes,
      colors: colors,
      images: images,
      salesNumber: salesNumber,
      stock: stock,
      archived: false,
      description: description,
      createdDate: isNew ? null : createdDate,
      sku: sku,
      tryOnImage: tryOnImage,
    );

    test('creating a product (with its SKU, for boys: a gender code beyond Men/Women)', () async {
      var repository = AdminProductRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      await expectScenario('productCreate', () async {
        right(await repository.saveProduct(draft(
          productId: 'newProduct01',
          isNew: true,
          gender: ProductGender.boys,
          title: 'Linen Shirt',
          colors: [ProductColorEntity(title: 'White', rgb: [255, 255, 255])],
          price: 1499,
          discountedPrice: 1199,
          sizes: const ['M', 'L'],
          images: const ['https://res.cloudinary.com/demo/image/upload/businesses/babli/Products/newProduct01/front.jpg'],
          salesNumber: 0,
          stock: 10,
          description: 'Breathable linen',
          sku: 'bf-linen-01',
          tryOnImage: 'https://res.cloudinary.com/demo/image/upload/businesses/babli/Products/newProduct01/tryon.png',
        )));
      });
    });

    test('editing a product (new SKU)', () async {
      await db.doc('Businesses/babli/Products/p2').set({
        'categoryId': 'men', 'colors': [{'title': 'Blue', 'rgb': [33, 97, 190]}], 'createdDate': createdDate,
        'discountedPrice': 699.5, 'gender': 1, 'images': ['https://picsum.photos/seed/p2a/600/600'], 'price': 999.5,
        'sizes': ['S', 'M', 'L'], 'productId': 'p2', 'salesNumber': 45, 'title': 'Denim Jacket', 'stock': 3,
        'archived': false, 'description': 'Blue denim', 'sku': 'SKU-P2',
        'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 10, 19, 8)), 'updatedBy': 'admin1',
      });
      var repository = AdminProductRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      await expectScenario('productUpdate', () async {
        right(await repository.saveProduct(draft(
          productId: 'p2',
          isNew: false,
          title: 'Denim Jacket (washed)',
          colors: [ProductColorEntity(title: 'Blue', rgb: [33, 97, 190])],
          price: 999.5,
          discountedPrice: 649,
          sizes: const ['S', 'M', 'L'],
          images: const ['https://picsum.photos/seed/p2a/600/600'],
          salesNumber: 45,
          stock: 5,
          description: 'Blue denim, stone washed',
          sku: 'SKU-P2-W',
        )));
      });
    });

    /// A migrated order as tool/migrate_tenant writes it (no status, code,
    /// timeline or createdAt).
    Map<String, dynamic> migratedOrder() => {
      'products': [
        {'productId': 'p1', 'productTitle': 'Product 1', 'productQuantity': 1, 'productColor': 'Black', 'productSize': 'M',
          'productPrice': 999.5, 'totalPrice': 699.5, 'productImage': 'https://picsum.photos/seed/p1a/600/600',
          'createdDate': '2026-10-20 12:34:56.789012', 'id': 'cartLine1'},
      ],
      'createdDate': '2026-10-20 12:40:00.000123',
      'itemCount': 1,
      'totalPrice': 699.5,
      'shippingAddress': '12 MG Road, Pune 411001',
      'userId': 'alice',
      'businessId': 'babli',
    };

    test('confirming a migrated order stamps status, timeline and code', () async {
      const orderId = 'aB3dE5gH7jK9mN1pQ3sT';
      await db.doc('Businesses/babli/Orders/$orderId').set(migratedOrder());
      var repository = AdminOrderRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      var order = right(await repository.getOrder(userId: 'alice', orderId: orderId));
      await expectScenario('orderConfirm', () async {
        right(await repository.updateStage(order, OrderStage.confirmed));
      });
    });

    test('cancelling a confirmed order with a reason', () async {
      const orderId = 'Cf0nF1rMeD2xY3zW4vU5';
      var placedAt = Timestamp.fromDate(DateTime.utc(2026, 10, 20, 7, 10));
      var confirmedAt = Timestamp.fromDate(DateTime.utc(2026, 10, 20, 8));
      await db.doc('Businesses/babli/Orders/$orderId').set({
        ...migratedOrder(),
        'status': 'confirmed',
        'code': OrderStageFlow.codeFromOrderId(orderId),
        'orderStatus': [
          {'title': 'Order Placed', 'done': true, 'createdDate': placedAt},
          {'title': 'Order Confirmed', 'done': true, 'createdDate': confirmedAt},
          {'title': 'Shipped', 'done': false, 'createdDate': placedAt},
          {'title': 'Delivered', 'done': false, 'createdDate': placedAt},
        ],
        'updatedAt': confirmedAt,
        'updatedBy': 'admin1',
      });
      var repository = AdminOrderRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      var order = right(await repository.getOrder(userId: 'alice', orderId: orderId));
      await expectScenario('orderCancel', () async {
        right(await repository.updateStage(order, OrderStage.cancelled, cancelReason: 'Customer asked to cancel'));
      });
    });

    test('restricting a shopper (Spark mode: the Firestore status only)', () async {
      await db.doc('Businesses/babli/Users/bob').set({
        'firstName': 'Test', 'lastName': 'bob', 'email': 'bob@example.com', 'gender': 2, 'age': '25-34', 'image': null,
        'userId': 'bob',
      });
      var repository = AdminUserRepositoryImpl(firestore: db, auth: signedIn('admin1'), flags: const AppFlags());
      await expectScenario('userStatus', () async {
        right(await repository.setAccountStatus('bob', AccountStatus.restricted));
      });
    });

    test('saving the store settings writes Settings/store and its audit entry in one batch', () async {
      var repository = AdminSettingsRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      await expectScenario('storeSettings', () async {
        right(await repository.saveStoreSettings(const StoreSettingsEntity(
          shippingFee: 49,
          freeShippingAbove: 999,
          contactEmail: ' help@babli.example ',
          contactPhone: '+91 98765 43210',
        )));
      });
    });

    test('saving the bulk upload column matching writes Settings/importMapping only', () async {
      var repository = ProductImportMappingRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      var auditBefore = (await db.collection('Businesses/babli/AuditLog').get()).docs.length;
      await expectScenario('importMapping', () async {
        right(await repository.saveMapping(const ProductImportMapping(
          headerRow: 3,
          headers: ['SNO.', 'ITEM CODE', 'LEVEL1', 'LEVEL2', 'ITEM NAME W/O SHADE', 'SHADE NAME', 'PACK NAME', 'MRP', '', ''],
          fields: {
            ProductImportField.sku: ImportFieldSource(column: 'ITEM CODE'),
            ProductImportField.title: ImportFieldSource(column: 'ITEM NAME W/O SHADE'),
            ProductImportField.category: ImportFieldSource(column: 'LEVEL2', value: 'men'),
            ProductImportField.gender: ImportFieldSource(column: 'LEVEL1', value: '3'),
            ProductImportField.price: ImportFieldSource(column: 'MRP'),
            ProductImportField.sizes: ImportFieldSource(column: 'PACK NAME'),
            ProductImportField.colors: ImportFieldSource(column: 'SHADE NAME', value: 'Assorted'),
            // Not set: not written.
            ProductImportField.stock: ImportFieldSource.none,
            // Fixed values only for the fields that take one: not written.
            ProductImportField.description: ImportFieldSource(value: 'ignored'),
          },
          groupBy: 'ITEM NAME W/O SHADE',
          trimLeadingZeros: true,
          genderValues: {'boys': ProductGender.boys, 'girls': ProductGender.girls, 'uniform': ProductGender.kids},
          categoryValues: {'kurta sets': 'men', 'frocks': 'women'},
        )));
      });
      expect((await db.collection('Businesses/babli/AuditLog').get()).docs, hasLength(auditBefore));
      // And it reads back.
      var loaded = right(await repository.getMapping())!;
      expect(loaded.genderValues['uniform'], ProductGender.kids);
      expect(loaded.source(ProductImportField.category), const ImportFieldSource(column: 'LEVEL2', value: 'men'));
    });

    test('saving the home section writes Settings/home only', () async {
      var repository = AdminSettingsRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      var auditBefore = (await db.collection('Businesses/babli/AuditLog').get()).docs.length;
      await expectScenario('homeSettings', () async {
        right(await repository.saveFeaturedCategories(
          const FeaturedCategoriesEntity(title: ' Shop by School ', categoryIds: ['somaiya', 'cnms'])));
      });
      expect((await db.collection('Businesses/babli/AuditLog').get()).docs, hasLength(auditBefore));
      var loaded = right(await repository.getFeaturedCategories());
      expect(loaded.displayTitle, 'Shop by School');
      expect(loaded.categoryIds, ['somaiya', 'cnms']);
    });

    test('saving COD writes the integration and its audit entry in one batch', () async {
      await db.doc('Businesses/babli/Integrations/cod').set({
        'providerId': 'cod', 'allowed': true, 'keysManagedBy': 'admin', 'enabled': false,
        'settings': {'extraCharge': 0, 'maxOrderValue': null}, 'status': 'off',
        'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 1, 10)), 'updatedBy': 'sa1',
      });
      var repository = AdminSettingsRepositoryImpl(firestore: db, auth: signedIn('admin1'));
      await expectScenario('integrationSave', () async {
        right(await repository.saveIntegration(const IntegrationEntity(
          providerId: 'cod',
          name: 'Cash on Delivery',
          allowed: true,
          enabled: true,
          settings: {'extraCharge': 20, 'maxOrderValue': 5000},
        )));
      });
    });
  });

  // ----------------------------------------------------------- Super Admin

  test('removing an admin: role, registry and audit entries in one batch', () async {
    await db.doc('Businesses/babli/Users/admin2').set({
      'firstName': 'Test', 'lastName': 'admin2', 'email': 'admin2@example.com', 'gender': 1, 'age': '', 'image': null,
      'userId': 'admin2', 'role': 'admin',
    });
    await db.doc('Businesses/babli/Admins/admin2').set({
      'uid': 'admin2', 'email': 'admin2@example.com', 'name': 'Admin Two', 'keyId': 'k' * 64,
      'activatedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 1, 10)), 'status': 'active',
    });
    var repository = FirestoreSuperAdminRepository(firestore: db, auth: signedIn('sa1'));
    await expectScenario('adminRemoval', () => repository.removeAdmin('babli', 'admin2'));
  });

  test('every fixture scenario is checked here', () {
    expect(scenarios.keys.toSet(), {
      'signup', 'cartAdd', 'favoriteAdd', 'orderCreate', 'productCreate', 'productUpdate', 'orderConfirm',
      'orderCancel', 'userStatus', 'storeSettings', 'integrationSave', 'importMapping', 'homeSettings', 'adminRemoval',
    });
  });
}

bool _isAutoId(String path) => path.endsWith('<auto>') || path.endsWith('<orderId>') || path.endsWith('<uid>');

String _parent(String path) => path.substring(0, path.lastIndexOf('/'));

String _fill(String text, Map<String, String> values) {
  var result = text;
  values.forEach((key, value) => result = result.replaceAll(key, value));
  return result;
}

/// [actual] equals the fixture value [expected]: same map keys, list
/// lengths, int/double types; `<serverTimestamp>` / `<timestamp>` are any
/// Timestamp, other placeholders are filled from [values].
void _expectValue(Object ? actual, Object ? expected, String where, Map<String, String> values) {
  switch (expected) {
    case '<serverTimestamp>':
    case '<timestamp>':
      expect(actual, isA<Timestamp>(), reason: where);
    case String text:
      expect(actual, _fill(text, values), reason: where);
    case int number:
      expect(actual, isA<int>(), reason: '$where must be an int');
      expect(actual, number, reason: where);
    case double number:
      expect(actual, isA<double>(), reason: '$where must be a double');
      expect(actual, number, reason: where);
    case Map map:
      expect(actual, isA<Map>(), reason: where);
      var actualMap = actual as Map;
      expect(actualMap.keys.toSet(), map.keys.toSet(), reason: '$where keys');
      for (var key in map.keys) {
        _expectValue(actualMap[key], map[key], '$where.$key', values);
      }
    case List list:
      expect(actual, isA<List>(), reason: where);
      var actualList = actual as List;
      expect(actualList, hasLength(list.length), reason: '$where length');
      for (var i = 0; i < list.length; i++) {
        _expectValue(actualList[i], list[i], '$where[$i]', values);
      }
    default:
      expect(actual, expected, reason: where);
  }
}

bool _deepEquals(Object ? a, Object ? b) {
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _deepEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
