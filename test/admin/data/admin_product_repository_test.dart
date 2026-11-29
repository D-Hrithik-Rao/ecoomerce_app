import 'dart:typed_data';

import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/cloudinary_uploader.dart';
import 'package:babli_fashion/data/product/models/product.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_storage_mocks/firebase_storage_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseStorage storage;
  late AdminProductRepositoryImpl repository;

  CollectionReference<Map<String, dynamic>> products() => firestore.collection('Businesses/babli/Products');
  CollectionReference<Map<String, dynamic>> categories() => firestore.collection('Businesses/babli/Categories');

  Future<Map<String, dynamic>?> productData(String id) async => (await products().doc(id).get()).data();

  Future<ProductEntity> loadProduct(String id) async {
    var list = valueOf(await repository.getProducts());
    return list.firstWhere((product) => product.productId == id);
  }

  bool stored(String path) => storage.storedDataMap.containsKey(path);

  Future<String> putImage(String path) async {
    var ref = storage.ref(path);
    await ref.putData(TestImages.jpeg);
    return ref.getDownloadURL();
  }

  ProductDraft newDraft({String id = 'p-new'}) {
    return ProductDraft(
      productId: id,
      isNew: true,
      title: '  Linen Shirt ',
      categoryId: ' men ',
      gender: 1,
      price: 1499,
      discountedPrice: 999,
      sizes: const [' S', 'M '],
      colors: [ProductColorEntity(title: ' Navy ', rgb: [20, 30, 90])],
      images: const [' https://example.com/a.jpg ', 'https://example.com/b.jpg'],
      salesNumber: 25,
      stock: 7,
      archived: false,
      description: '  Breathable linen.  ',
      createdDate: null,
      sku: ' bf linen 01 ',
    );
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    storage = MockFirebaseStorage();
    repository = AdminProductRepositoryImpl(firestore: firestore, auth: signedInAdmin(), storage: storage, imageHost: const CloudinaryUploader.disabled());
  });

  group('products', () {
    test('newProductId returns a fresh document id', () {
      var first = repository.newProductId();
      var second = repository.newProductId();
      expect(first, isNotEmpty);
      expect(first, isNot(second));
    });

    test('saving a new product writes the full customer schema and round-trips through ProductModel.fromMap', () async {
      var saved = valueOf(await repository.saveProduct(newDraft()));

      var raw = (await productData('p-new'))!;
      expect(raw.keys.toSet(), {
        'productId', 'title', 'categoryId', 'gender', 'price', 'discountedPrice', 'salesNumber',
        'createdDate', 'images', 'sizes', 'colors', 'stock', 'archived', 'description', 'sku',
        'subcategoryId', 'tryOnImage', 'updatedAt', 'updatedBy',
      });
      expect(raw['productId'], 'p-new');
      expect(raw['title'], 'Linen Shirt');
      expect(raw['categoryId'], 'men');
      expect(raw['price'], isA<double>());
      expect(raw['price'], 1499.0);
      expect(raw['discountedPrice'], isA<double>());
      expect(raw['discountedPrice'], 999.0);
      expect(raw['gender'], isA<int>());
      expect(raw['salesNumber'], isA<int>());
      expect(raw['createdDate'], isA<Timestamp>());
      expect(raw['sizes'], ['S', 'M']);
      expect(raw['images'], ['https://example.com/a.jpg', 'https://example.com/b.jpg']);
      expect(raw['colors'], [
        {'title': 'Navy', 'rgb': [20, 30, 90]},
      ]);
      expect(raw['stock'], 7);
      expect(raw['archived'], isFalse);
      expect(raw['description'], 'Breathable linen.');
      expect(raw['sku'], 'BFLINEN01');
      expect(raw['updatedBy'], adminUid);
      expect(raw['updatedAt'], isA<Timestamp>());

      // The store parses it exactly like a seeded product.
      var customer = ProductModel.fromMap(raw).toEntity();
      expect(customer.productId, 'p-new');
      expect(customer.title, 'Linen Shirt');
      expect(customer.price, 1499);
      expect(customer.discountedPrice, 999);
      expect(customer.colors.single.rgb, [20, 30, 90]);
      expect(customer.stock, 7);
      expect(customer.archived, isFalse);
      expect(customer.description, 'Breathable linen.');
      expect(customer.sku, 'BFLINEN01');

      expect(saved.title, 'Linen Shirt');
      expect(saved.sku, 'BFLINEN01');
      expect(saved.createdDate, raw['createdDate']);
    });

    test('saving an existing product updates it, keeps createdDate and unknown fields, adds the SKU', () async {
      var created = DateTime(2026, 9, 1, 10);
      await products().doc('p1').set(productDoc('p1', created: created, extra: {'legacyNote': 'keep me', 'stock': 4}));
      var existing = await loadProduct('p1');

      var edit = ProductDraft.fromEntity(existing).copyWith(
        title: 'Classic Tee',
        price: 1099,
        discountedPrice: 0,
        stock: () => null,
        archived: true,
        description: 'Updated description',
        sku: 'bf-classic',
      );
      // Products created before SKUs existed get one on their first edit.
      expect(existing.sku, '');
      var saved = valueOf(await repository.saveProduct(edit));

      var raw = (await productData('p1'))!;
      expect(raw['legacyNote'], 'keep me');
      expect(raw['createdDate'], Timestamp.fromDate(created));
      expect(raw['title'], 'Classic Tee');
      expect(raw['price'], isA<double>());
      expect(raw['price'], 1099.0);
      expect(raw['discountedPrice'], 0.0);
      expect(raw.containsKey('stock'), isTrue);
      expect(raw['stock'], isNull);
      expect(raw['archived'], isTrue);
      expect(raw['description'], 'Updated description');
      expect(raw['sku'], 'BF-CLASSIC');
      expect(raw['updatedBy'], adminUid);

      var customer = ProductModel.fromMap(raw).toEntity();
      expect(customer.title, 'Classic Tee');
      expect(customer.archived, isTrue);
      expect(customer.stock, isNull);
      expect(saved.archived, isTrue);
    });

    test('refuses an invalid draft, a deleted product and a signed-out session', () async {
      expect(
        errorOf(await repository.saveProduct(newDraft().copyWith(sizes: const []))),
        'Add at least one size.',
      );
      expect((await products().get()).docs, isEmpty);

      var ghost = newDraft(id: 'gone');
      var edit = ProductDraft(
        productId: ghost.productId,
        isNew: false,
        title: ghost.title,
        categoryId: ghost.categoryId,
        gender: ghost.gender,
        price: ghost.price,
        discountedPrice: ghost.discountedPrice,
        sizes: ghost.sizes,
        colors: ghost.colors,
        images: ghost.images,
        salesNumber: ghost.salesNumber,
        stock: ghost.stock,
        archived: ghost.archived,
        description: ghost.description,
        createdDate: Timestamp.now(),
        sku: ghost.sku,
      );
      expect(errorOf(await repository.saveProduct(edit)), AdminErrorMessages.notFound);

      var signedOutRepository = AdminProductRepositoryImpl(firestore: firestore, auth: signedOut(), storage: storage, imageHost: const CloudinaryUploader.disabled());
      expect(errorOf(await signedOutRepository.saveProduct(newDraft())), AdminErrorMessages.sessionExpired);
      expect((await products().get()).docs, isEmpty);
    });

    test('an SKU is required and is stored normalised', () async {
      expect(
        errorOf(await repository.saveProduct(newDraft().copyWith(sku: '  '))),
        'Enter an SKU code, e.g. BF-TSHIRT-001.',
      );
      expect(
        errorOf(await repository.saveProduct(newDraft().copyWith(sku: 'BF#1'))),
        'Use only letters, digits and - _ . / in the SKU, starting with a letter or digit.',
      );
      expect((await products().get()).docs, isEmpty);
    });

    test('SKUs are unique: a used SKU is refused, saving the same product again is fine', () async {
      await products().doc('p-blue').set(productDoc('p-blue', title: 'Blue Shirt', extra: {'sku': 'BF-001'}));

      expect(
        errorOf(await repository.saveProduct(newDraft(id: 'p-new').copyWith(sku: ' bf-001'))),
        'SKU "BF-001" is already used by "Blue Shirt". Use a different SKU.',
      );
      expect((await products().doc('p-new').get()).exists, isFalse);

      var saved = valueOf(await repository.saveProduct(newDraft(id: 'p-new').copyWith(sku: 'BF-002')));
      expect(saved.sku, 'BF-002');

      // Saving it again with its own SKU is not a conflict.
      var again = ProductDraft.fromEntity(await loadProduct('p-new')).copyWith(title: 'Linen Shirt v2');
      expect(valueOf(await repository.saveProduct(again)).title, 'Linen Shirt v2');

      // Changing it to an SKU another product uses is refused.
      expect(
        errorOf(await repository.saveProduct(again.copyWith(sku: 'BF-001'))),
        'SKU "BF-001" is already used by "Blue Shirt". Use a different SKU.',
      );
      expect((await productData('p-new'))!['sku'], 'BF-002');

      await products().doc('p-untitled').set({'sku': 'BF-003'});
      expect(
        errorOf(await repository.saveProduct(again.copyWith(sku: 'BF-003'))),
        'SKU "BF-003" is already used by another product. Use a different SKU.',
      );
    });

    test('offline, nothing is saved: the SKU is only checked on the server, never in the offline copy', () async {
      // The offline copy on this device does not have the product that
      // already uses this SKU, so it must not be asked.
      var offline = OfflineFirestore();
      var offlineRepository = AdminProductRepositoryImpl(firestore: offline, auth: signedInAdmin(), storage: storage, imageHost: const CloudinaryUploader.disabled());

      expect(errorOf(await offlineRepository.saveProduct(newDraft())), AdminErrorMessages.unavailable);
      expect(offline.serverReads, 1);
      expect((await offline.collection('Businesses/babli/Products').get()).docs, isEmpty);
    });

    test('archive and stock updates keep working for products without an SKU', () async {
      await products().doc('legacy').set(productDoc('legacy', extra: {'stock': 2}));
      var product = await loadProduct('legacy');
      expect(product.sku, '');
      var archived = valueOf(await repository.setArchived(product, true));
      var restocked = valueOf(await repository.updateStock(archived, 8));
      var raw = (await productData('legacy'))!;
      expect(raw['archived'], isTrue);
      expect(raw['stock'], 8);
      expect(raw.containsKey('sku'), isFalse);
      expect(restocked.sku, '');
    });

    test('getProducts lists every readable product newest first, archived included', () async {
      await products().doc('p-old').set(productDoc('p-old', created: DateTime(2026, 1, 1)));
      await products().doc('p-new').set(productDoc('p-new', created: DateTime(2026, 10, 1), extra: {'archived': true}));
      await products().doc('p-mid').set(productDoc('p-mid', created: DateTime(2026, 5, 1), extra: {'productId': 'stale-id'}));
      await products().doc('broken').set({...productDoc('broken'), 'title': null});

      var list = valueOf(await repository.getProducts());

      expect(list.map((product) => product.productId), ['p-new', 'p-mid', 'p-old']);
      expect(list.first.archived, isTrue);
    });

    test('setArchived and updateStock write partial updates with the admin stamp', () async {
      await products().doc('p1').set(productDoc('p1', extra: {'stock': 9}));
      var product = await loadProduct('p1');

      var archived = valueOf(await repository.setArchived(product, true));
      var raw = (await productData('p1'))!;
      expect(raw['archived'], isTrue);
      expect(raw['updatedBy'], adminUid);
      expect(raw['updatedAt'], isA<Timestamp>());
      expect(raw['title'], 'Classic T-Shirt');
      expect(archived.archived, isTrue);
      expect(archived.stock, 9);

      var restocked = valueOf(await repository.updateStock(archived, 3));
      expect((await productData('p1'))!['stock'], 3);
      expect(restocked.stock, 3);
      expect(restocked.archived, isTrue);

      var untracked = valueOf(await repository.updateStock(restocked, null));
      raw = (await productData('p1'))!;
      expect(raw.containsKey('stock'), isTrue);
      expect(raw['stock'], isNull);
      expect(untracked.stock, isNull);

      expect(errorOf(await repository.updateStock(untracked, -1)), 'Stock cannot be negative.');
      expect((await productData('p1'))!['stock'], isNull);
    });

    test('deleteProduct removes the document but keeps its images for past orders', () async {
      var own = await putImage('Businesses/babli/Products/Images/p1/1_front.jpg');
      await products().doc('p1').set(productDoc('p1', images: [
        own,
        'https://picsum.photos/seed/p1/600/600',
      ]));
      await products().doc('p2').set(productDoc('p2'));
      var product = await loadProduct('p1');

      var message = valueOf(await repository.deleteProduct(product));

      expect(message, '"Classic T-Shirt" was deleted.');
      expect((await products().doc('p1').get()).exists, isFalse);
      // Orders, carts and favorites keep this URL in their own copies.
      expect(stored('Businesses/babli/Products/Images/p1/1_front.jpg'), isTrue);
      expect((await products().doc('p2').get()).exists, isTrue);
    });

    test('deleting an already deleted product still succeeds', () async {
      await products().doc('p1').set(productDoc('p1'));
      var product = await loadProduct('p1');
      await products().doc('p1').delete();

      expect(valueOf(await repository.deleteProduct(product)), '"Classic T-Shirt" was already deleted.');
    });
  });

  group('image uploads', () {
    Map<String, dynamic> metadataOf(String path) => storage.storedSettableMetadataMap[path]!;

    test('uploads to the product folder with a safe name and an explicit content type', () async {
      var url = valueOf(await repository.uploadProductImage(
        productId: 'p1',
        bytes: TestImages.jpeg,
        fileName: '/storage/emulated/0/DCIM/My Photo (1).JPG',
      ));

      var path = storage.storedDataMap.keys.single;
      expect(path, matches(RegExp(r'^Businesses/babli/Products/Images/p1/\d+_My_Photo_1\.jpg$')));
      expect(metadataOf(path)['contentType'], 'image/jpeg');
      expect(url, endsWith(path));
    });

    test('detects the real format from the bytes, else trusts the extension', () async {
      // image_picker can keep a .heic name on an image it re-encoded to JPEG.
      valueOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.jpeg, fileName: 'scaled_IMG_0042.heic'));
      valueOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.unknown, fileName: 'banner.png'));
      valueOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.webp, fileName: 'look.webp'));
      valueOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.gif, fileName: 'spin'));

      var types = {
        for (var path in storage.storedDataMap.keys) path.split('_').last: metadataOf(path)['contentType'],
      };
      expect(types, {
        '0042.jpg': 'image/jpeg',
        'banner.png': 'image/png',
        'look.webp': 'image/webp',
        'spin.gif': 'image/gif',
      });
    });

    test('refuses unsupported, empty and oversized files and signed-out sessions', () async {
      expect(
        errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.svg, fileName: 'logo.svg')),
        'Unsupported image format. Use JPG, PNG, WEBP or GIF.',
      );
      expect(
        errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.heic, fileName: 'photo.heic')),
        AdminErrorMessages.unsupportedImage,
      );
      expect(
        errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.unknown, fileName: 'document')),
        AdminErrorMessages.unsupportedImage,
      );
      expect(
        errorOf(await repository.uploadProductImage(productId: 'p1', bytes: Uint8List(0), fileName: 'empty.jpg')),
        AdminErrorMessages.emptyImage,
      );
      expect(
        errorOf(await repository.uploadProductImage(productId: 'p1', bytes: Uint8List(5 * 1024 * 1024), fileName: 'huge.jpg')),
        AdminErrorMessages.imageTooLarge,
      );

      var signedOutRepository = AdminProductRepositoryImpl(firestore: firestore, auth: signedOut(), storage: storage, imageHost: const CloudinaryUploader.disabled());
      expect(
        errorOf(await signedOutRepository.uploadProductImage(productId: 'p1', bytes: TestImages.jpeg, fileName: 'a.jpg')),
        AdminErrorMessages.sessionExpired,
      );
      expect(storage.storedDataMap.keys, isEmpty);
    });

    test('category images go to Categories/Images', () async {
      var url = valueOf(await repository.uploadCategoryImage(bytes: TestImages.png, fileName: 'Men.png'));

      var path = storage.storedDataMap.keys.single;
      expect(path, matches(RegExp(r'^Businesses/babli/Categories/Images/\d+_Men\.png$')));
      expect(metadataOf(path)['contentType'], 'image/png');
      expect(url, endsWith(path));
    });
  });

  group('categories', () {
    test('getCategories maps tolerantly and sorts by title', () async {
      await categories().doc('women').set({'categoryId': 'women', 'title': 'Women', 'image': 'https://example.com/w.jpg'});
      await categories().doc('bags').set({'title': 'bags'});
      await categories().doc('men').set({'categoryId': 'men', 'title': 'Men', 'image': 5});

      var list = valueOf(await repository.getCategories());

      expect(list.map((category) => category.categoryId), ['bags', 'men', 'women']);
      expect(list[0].image, '');
      expect(list[1].image, '5');
    });

    test('new categories get a unique slug id and exactly the category fields', () async {
      var first = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: ' Summer Sale! ', image: ' https://example.com/s.jpg '),
      ));
      await settle();
      var second = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'Summer  sale', image: 'https://example.com/s2.jpg'),
      ));
      await settle();
      var third = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'SUMMER SALE', image: 'https://example.com/s3.jpg'),
      ));
      await settle();
      var unicode = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'साड़ी', image: 'https://example.com/saree.jpg'),
      ));
      await settle();

      expect([first.categoryId, second.categoryId, third.categoryId], ['summer-sale', 'summer-sale-2', 'summer-sale-3']);
      expect(unicode.categoryId, 'category');
      expect(first.title, 'Summer Sale!');
      expect(first.image, 'https://example.com/s.jpg');

      var raw = (await categories().doc('summer-sale').get()).data()!;
      expect(raw.keys.toSet(), {'categoryId', 'title', 'image', 'parentId', 'updatedAt', 'updatedBy'});
      expect(raw['parentId'], '');
      expect(raw['categoryId'], 'summer-sale');
      expect(raw['title'], 'Summer Sale!');
      expect(raw['image'], 'https://example.com/s.jpg');
      expect(raw['updatedBy'], adminUid);
      expect(raw['updatedAt'], isA<Timestamp>());
      expect((await categories().doc('summer-sale-2').get()).data()!['title'], 'Summer  sale');
    });

    test('editing a category updates only its title and image', () async {
      await categories().doc('men').set({'categoryId': 'men', 'title': 'Men', 'image': 'https://example.com/old.jpg'});

      var saved = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: 'men', title: 'Menswear', image: 'https://example.com/new.jpg'),
      ));

      var raw = (await categories().doc('men').get()).data()!;
      expect(raw['categoryId'], 'men');
      expect(raw['title'], 'Menswear');
      expect(raw['image'], 'https://example.com/new.jpg');
      expect(raw['updatedBy'], adminUid);
      expect(saved.categoryId, 'men');
      expect(errorOf(await repository.saveCategory(const CategoryDraft(categoryId: null, title: ' ', image: 'x'))), 'Enter a category name.');
      // The photo is optional: a category can be saved without one.
      var noPhoto = valueOf(await repository.saveCategory(const CategoryDraft(categoryId: null, title: 'Kids', image: '')));
      expect(noPhoto.image, '');
      expect((await categories().doc(noPhoto.categoryId).get()).data()!['image'], '');
    });

    test('subcategories: a parent must be a top-level category; one with subcategories stays top-level', () async {
      await categories().doc('uniform').set({'categoryId': 'uniform', 'title': 'Uniform', 'image': ''});
      await categories().doc('somaiya').set({'categoryId': 'somaiya', 'title': 'Somaiya', 'image': '', 'parentId': 'uniform'});

      var sub = valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'CNMS', image: '', parentId: 'uniform')));
      expect(sub.parentId, 'uniform');
      expect((await categories().doc(sub.categoryId).get()).data()!['parentId'], 'uniform');

      expect(errorOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'Deep', image: '', parentId: 'somaiya'))),
        'A subcategory cannot have subcategories. Choose a top-level category as the parent.');
      expect(errorOf(await repository.saveCategory(
        const CategoryDraft(categoryId: null, title: 'Lost', image: '', parentId: 'gone'))),
        'The parent category no longer exists. Refresh and choose another one.');
      await categories().doc('shirts').set({'categoryId': 'shirts', 'title': 'Shirts', 'image': ''});
      expect(errorOf(await repository.saveCategory(
        const CategoryDraft(categoryId: 'uniform', title: 'Uniform', image: '', parentId: 'shirts'))),
        'This category has subcategories, so it cannot become a subcategory. Move or delete its subcategories first.');
      expect(errorOf(await repository.saveCategory(
        const CategoryDraft(categoryId: 'uniform', title: 'Uniform', image: '', parentId: 'uniform'))),
        'Choose another parent category.');
    });

    test('moving a category under a parent files its products under the parent, and back', () async {
      await categories().doc('uniform').set({'categoryId': 'uniform', 'title': 'Uniform', 'image': ''});
      await categories().doc('ties').set({'categoryId': 'ties', 'title': 'Ties', 'image': ''});
      await products().doc('p1').set(productDoc('p1', categoryId: 'ties'));
      await products().doc('p2').set(productDoc('p2', categoryId: 'uniform'));

      valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: 'ties', title: 'Ties', image: '', parentId: 'uniform')));
      var moved = (await productData('p1'))!;
      expect(moved['categoryId'], 'uniform');
      expect(moved['subcategoryId'], 'ties');
      expect(moved['updatedBy'], isNotEmpty);
      expect((await productData('p2'))!['subcategoryId'], isNull);

      // A rename keeps everything where it is.
      valueOf(await repository.saveCategory(
        const CategoryDraft(categoryId: 'ties', title: 'School Ties', image: '', parentId: 'uniform')));
      expect((await productData('p1'))!['subcategoryId'], 'ties');

      valueOf(await repository.saveCategory(const CategoryDraft(categoryId: 'ties', title: 'Ties', image: '')));
      var back = (await productData('p1'))!;
      expect(back['categoryId'], 'ties');
      expect(back['subcategoryId'], '');
    });

    test('a subcategory with products, or a category with subcategories, cannot be deleted', () async {
      await categories().doc('uniform').set({'categoryId': 'uniform', 'title': 'Uniform', 'image': ''});
      await categories().doc('somaiya').set({'categoryId': 'somaiya', 'title': 'Somaiya', 'image': '', 'parentId': 'uniform'});
      await products().doc('p1').set(productDoc('p1', categoryId: 'uniform', extra: {'subcategoryId': 'somaiya'}));
      await products().doc('p1').update({'categoryId': 'other'});

      expect(errorOf(await repository.deleteCategory(CategoryEntity(categoryId: 'somaiya', title: 'Somaiya', image: ''))),
        'This subcategory still has products. Move them to another subcategory or remove their subcategory first.');
      expect(errorOf(await repository.deleteCategory(CategoryEntity(categoryId: 'uniform', title: 'Uniform', image: ''))),
        'This category has subcategories. Delete them or move them to another category first.');
      expect((await categories().doc('somaiya').get()).exists, isTrue);
    });

    test('a category that still has products cannot be deleted', () async {
      await categories().doc('men').set({'categoryId': 'men', 'title': 'Men', 'image': 'https://example.com/men.jpg'});
      await products().doc('p1').set(productDoc('p1', categoryId: 'men', extra: {'archived': true}));

      var result = await repository.deleteCategory(CategoryEntity(categoryId: 'men', title: 'Men', image: 'https://example.com/men.jpg'));

      expect(errorOf(result), 'This category still has products. Move or delete them first.');
      expect((await categories().doc('men').get()).exists, isTrue);
    });

    test('deleting an unused category removes it and its own unshared image', () async {
      var image = await putImage('Businesses/babli/Categories/Images/1_bags.jpg');
      var sharedImage = await putImage('Businesses/babli/Categories/Images/2_sale.jpg');
      await categories().doc('bags').set({'categoryId': 'bags', 'title': 'Bags', 'image': image});
      await categories().doc('sale').set({'categoryId': 'sale', 'title': 'Sale', 'image': sharedImage});
      await categories().doc('offers').set({'categoryId': 'offers', 'title': 'Offers', 'image': sharedImage});

      expect(
        valueOf(await repository.deleteCategory(CategoryEntity(categoryId: 'bags', title: 'Bags', image: image))),
        'Category "Bags" was deleted.',
      );
      expect(
        valueOf(await repository.deleteCategory(CategoryEntity(categoryId: 'sale', title: 'Sale', image: sharedImage))),
        'Category "Sale" was deleted.',
      );

      expect((await categories().doc('bags').get()).exists, isFalse);
      expect((await categories().doc('sale').get()).exists, isFalse);
      expect(stored('Businesses/babli/Categories/Images/1_bags.jpg'), isFalse);
      // Still used by "Offers".
      expect(stored('Businesses/babli/Categories/Images/2_sale.jpg'), isTrue);
    });
  });
}
