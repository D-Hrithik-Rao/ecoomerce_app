import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/data/product/models/product.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';

import '../helpers/admin_errors.dart';
import '../helpers/admin_ids.dart';
import '../helpers/admin_storage.dart';
import '../models/admin_category_model.dart';
import '../models/admin_product_model.dart';
import '../source/admin_firebase.dart';
import '../source/admin_image_uploader.dart';
import '../source/cloudinary_uploader.dart';

/// Products and categories of this business (`Businesses/{bid}/Products`
/// and `/Categories`), with their images on Cloudinary under
/// `businesses/{bid}/…` (Firebase Storage only when Cloudinary is not
/// configured; it is unused on the Spark plan).
class AdminProductRepositoryImpl extends AdminProductRepository {
  static const _productMissing = 'This product no longer exists. Refresh and try again.';
  static const _categoryMissing = 'This category no longer exists. Refresh and try again.';
  static const _maxSlugAttempts = 50;

  /// Products updated per batch when a category's parent changes.
  static const _moveBatchSize = 400;

  /// For reads that must not answer from this device's offline copy of the
  /// database, which can miss products saved elsewhere: the SKU checks and
  /// the bulk upload's view of the catalog. Offline they fail with
  /// "unavailable" instead.
  static const _fromServer = GetOptions(source: Source.server);

  final AdminFirebase _firebase;

  /// Photo uploads go here instead of Firebase Storage when it is configured
  /// (lib/core/constants/image_hosting_config.dart).
  final CloudinaryUploader _imageHost;

  AdminProductRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirebaseStorage ? storage,
    CloudinaryUploader imageHost = const CloudinaryUploader.fromConfig(),
    FirestorePaths ? paths,
  }) : _firebase = AdminFirebase(firestore: firestore, auth: auth, storage: storage, paths: paths),
       _imageHost = imageHost;

  // ------------------------------------------------------------- Products

  @override
  String newProductId() => _firebase.products.doc().id;

  @override
  Future<Either<String, List<ProductEntity>>> getProducts() => _getProducts();

  @override
  Future<Either<String, List<ProductEntity>>> getProductsFromServer() => _getProducts(_fromServer);

  Future<Either<String, List<ProductEntity>>> _getProducts([GetOptions ? options]) {
    return guardAdmin(() async {
      var snapshot = await _firebase.products.get(options);
      return AdminProductModel.parseAll(snapshot.docs);
    });
  }

  @override
  Future<Either<String, ProductEntity>> saveProduct(ProductDraft draft) async {
    // The rules refuse invalid products with a bare permission error, so
    // validate here too.
    var errors = ProductDraftValidator.validate(draft);
    if (errors.isNotEmpty) return Left(errors.values.first);
    if (!AdminIds.isValid(draft.productId)) return const Left(_productMissing);

    return guardAdmin(() async {
      var stamp = _firebase.adminStamp();
      var model = AdminProductModel.fromDraft(draft);
      // SKUs are unique. The rules cannot look at other products, so this is
      // checked here, on the server (two admins saving the same SKU at the
      // same moment could still both succeed).
      var sameSku = await _firebase.products.where('sku', isEqualTo: model.sku).limit(2).get(_fromServer);
      var other = sameSku.docs.where((doc) => doc.id != draft.productId).firstOrNull;
      if (other != null) {
        throw AdminDataException(ProductDraftValidator.skuInUse(model.sku, _SkuOwner.of(other).label));
      }
      var data = {...model.toMap(), ...stamp};
      var ref = _firebase.products.doc(draft.productId);
      if (draft.isNew) {
        await ref.set(data);
      } else {
        // update() keeps fields this app does not know about.
        await ref.update(data);
      }
      return model.toEntity();
    });
  }

  @override
  Future<Either<String, ProductEntity>> setArchived(ProductEntity product, bool archived) async {
    if (!AdminIds.isValid(product.productId)) return const Left(_productMissing);
    return guardAdmin(() async {
      await _firebase.products.doc(product.productId).update({
        'archived': archived,
        ..._firebase.adminStamp(),
      });
      return AdminProductModel.copy(product, archived: archived);
    });
  }

  @override
  Future<Either<String, ProductEntity>> updateStock(ProductEntity product, int ? stock) async {
    if (!AdminIds.isValid(product.productId)) return const Left(_productMissing);
    if (stock != null && stock < 0) return const Left('Stock cannot be negative.');
    return guardAdmin(() async {
      await _firebase.products.doc(product.productId).update({
        // null = stock not tracked.
        'stock': stock,
        ..._firebase.adminStamp(),
      });
      return AdminProductModel.copy(product, updateStock: true, stock: stock);
    });
  }

  @override
  Future<Either<String, String>> deleteProduct(ProductEntity product) async {
    if (!AdminIds.isValid(product.productId)) return const Left(_productMissing);
    return guardAdmin(() async {
      var ref = _firebase.products.doc(product.productId);
      var snapshot = await ref.get();
      // The product's images stay in Storage: past orders, carts and
      // favorites keep the image URLs in their own copies of the product.
      await ref.delete();
      return snapshot.exists
        ? '"${product.title}" was deleted.'
        : '"${product.title}" was already deleted.';
    });
  }

  @override
  Future<Either<String, String>> uploadProductImage({
    required String productId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (!AdminIds.isValid(productId)) return const Left(_productMissing);
    return _uploadImage(
      folder: _firebase.paths.productImagesFolder(productId),
      bytes: bytes,
      fileName: fileName,
    );
  }

  // ----------------------------------------------------------- Categories

  @override
  Future<Either<String, List<CategoryEntity>>> getCategories() {
    return guardAdmin(() async {
      var snapshot = await _firebase.categories.get();
      var categories = snapshot.docs
        .map((doc) => AdminCategoryModel.fromMap(doc.id, doc.data()).toEntity())
        .toList();
      categories.sort(AdminCategoryModel.compareByTitle);
      return categories;
    });
  }

  @override
  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft) async {
    var title = draft.title.trim();
    var image = draft.image.trim();
    var parentId = draft.parentId.trim();
    if (title.isEmpty) return const Left('Enter a category name.');
    var categoryId = draft.categoryId;
    if (!draft.isNew && !AdminIds.isValid(categoryId)) return const Left(_categoryMissing);
    if (parentId.isNotEmpty && (!AdminIds.isValid(parentId) || parentId == categoryId)) {
      return const Left('Choose another parent category.');
    }

    return guardAdmin(() async {
      var stamp = _firebase.adminStamp();
      if (parentId.isNotEmpty) {
        // One level only: the parent is a top-level category.
        var parent = await _firebase.categories.doc(parentId).get();
        if (!parent.exists) {
          throw const AdminDataException('The parent category no longer exists. Refresh and choose another one.');
        }
        var parentsParent = parent.data()?['parentId'];
        if (parentsParent is String && parentsParent.trim().isNotEmpty) {
          throw const AdminDataException('A subcategory cannot have subcategories. Choose a top-level category '
            'as the parent.');
        }
      }
      if (categoryId != null) {
        var ref = _firebase.categories.doc(categoryId);
        var current = await ref.get();
        if (!current.exists) throw const AdminDataException(_categoryMissing);
        var oldParent = current.data()?['parentId'];
        var parentChanged = (oldParent is String ? oldParent.trim() : '') != parentId;
        if (parentChanged && parentId.isNotEmpty) {
          var children = await _firebase.categories.where('parentId', isEqualTo: categoryId).limit(1).get();
          if (children.docs.isNotEmpty) {
            throw const AdminDataException('This category has subcategories, so it cannot become a subcategory. '
              'Move or delete its subcategories first.');
          }
        }
        await ref.update({
          'title': title,
          'image': image,
          'parentId': parentId,
          ...stamp,
        });
        if (parentChanged) await _moveProducts(categoryId, parentId, stamp);
        return CategoryEntity(categoryId: categoryId, title: title, image: image, parentId: parentId);
      }

      // New category: id from the title, made unique with -2, -3, ... The
      // transaction re-checks every candidate, so two admins can never
      // overwrite each other's category.
      var base = AdminIds.slug(title);
      return _firebase.firestore.runTransaction((transaction) async {
        for (var attempt = 1; attempt <= _maxSlugAttempts; attempt++) {
          var id = attempt == 1 ? base : '$base-$attempt';
          var ref = _firebase.categories.doc(id);
          var existing = await transaction.get(ref);
          if (existing.exists) continue;
          transaction.set(ref, {
            'categoryId': id,
            'title': title,
            'image': image,
            'parentId': parentId,
            ...stamp,
          });
          return CategoryEntity(categoryId: id, title: title, image: image, parentId: parentId);
        }
        throw const AdminDataException('Too many categories use this name. Choose a different name.');
      });
    });
  }

  /// Keeps the products of [categoryId] in the store's lists after its
  /// parent changed: as a subcategory of [parentId] its products are filed
  /// under the parent (categoryId) with it as their subcategory; back at the
  /// top level, products filed under it as a subcategory move to it.
  Future<void> _moveProducts(String categoryId, String parentId, Map<String, dynamic> stamp) async {
    var moves = <DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>{};
    var asSubcategory = await _firebase.products.where('subcategoryId', isEqualTo: categoryId).get();
    if (parentId.isEmpty) {
      for (var doc in asSubcategory.docs) {
        moves[doc.reference] = {'categoryId': categoryId, 'subcategoryId': ''};
      }
    } else {
      var direct = await _firebase.products.where('categoryId', isEqualTo: categoryId).get();
      for (var doc in [...direct.docs, ...asSubcategory.docs]) {
        moves[doc.reference] = {'categoryId': parentId, 'subcategoryId': categoryId};
      }
    }
    var refs = moves.keys.toList();
    for (var start = 0; start < refs.length; start += _moveBatchSize) {
      var batch = _firebase.firestore.batch();
      for (var ref in refs.skip(start).take(_moveBatchSize)) {
        batch.update(ref, {...moves[ref]!, ...stamp});
      }
      try {
        await batch.commit();
      } on FirebaseException catch (error) {
        throw AdminDataException('The category was saved, but only $start of ${refs.length} of its products '
          'were moved (${error.message ?? error.code}). Save the category again to move the rest.');
      }
    }
  }

  @override
  Future<Either<String, String>> deleteCategory(CategoryEntity category) async {
    if (!AdminIds.isValid(category.categoryId)) return const Left(_categoryMissing);
    return guardAdmin(() async {
      // Archived products count too: they still point at the category.
      var inUse = await _firebase.products
        .where('categoryId', isEqualTo: category.categoryId)
        .limit(1)
        .get();
      if (inUse.docs.isNotEmpty) {
        throw const AdminDataException('This category still has products. Move or delete them first.');
      }
      var inSubcategory = await _firebase.products
        .where('subcategoryId', isEqualTo: category.categoryId)
        .limit(1)
        .get();
      if (inSubcategory.docs.isNotEmpty) {
        throw const AdminDataException('This subcategory still has products. Move them to another subcategory '
          'or remove their subcategory first.');
      }
      var children = await _firebase.categories.where('parentId', isEqualTo: category.categoryId).limit(1).get();
      if (children.docs.isNotEmpty) {
        throw const AdminDataException('This category has subcategories. Delete them or move them to another '
          'category first.');
      }

      var ref = _firebase.categories.doc(category.categoryId);
      var snapshot = await ref.get();
      var images = <String>{category.image};
      var storedImage = snapshot.data()?['image'];
      if (storedImage is String) images.add(storedImage);

      await ref.delete();
      await _deleteImages(images, _firebase.paths.categoryImagesFolder);
      return snapshot.exists
        ? 'Category "${category.title}" was deleted.'
        : 'Category "${category.title}" was already deleted.';
    });
  }

  @override
  Future<Either<String, String>> uploadCategoryImage({
    required Uint8List bytes,
    required String fileName,
  }) {
    return _uploadImage(
      folder: _firebase.paths.categoryImagesFolder,
      bytes: bytes,
      fileName: fileName,
    );
  }

  // ---------------------------------------------------------- Bulk import

  /// Rows written per batch. The rules accept full batches of 500 of the
  /// largest products (the emulator tests commit such batches; isAdmin()
  /// reads the admin's profile once per batch), but one request may carry
  /// at most 10 MiB (4 MiB in the emulator) and the largest product the
  /// form allows is about 20 KB, so only about 190 of them fit. 50 keeps
  /// every commit under about 1 MB, so it finishes well within
  /// [adminOperationTimeout] on a slow connection, gives a 500-row file ten
  /// progress steps and limits the row-by-row retry after a failed batch to
  /// 50 writes.
  static const importChunkSize = 50;

  /// Values one `whereIn` query may compare (Firestore allows 30).
  static const _maxWhereIn = 30;

  @override
  Future<Either<String, ProductImportResult>> importProducts(
    List<ProductImportRow> rows, {
    ProductImportProgress ? onProgress,
  }) async {
    // Invalid and unchanged rows are not imported and get no outcome.
    var importable = rows.where((row) => row.isImportable).toList();
    Map<String, dynamic> stamp;
    try {
      stamp = _firebase.adminStamp();
    } on AdminDataException catch (error) {
      return Left(error.message);
    }
    if (importable.isEmpty) return const Right(ProductImportResult([]));

    var startedAt = DateTime.now();
    var skusInImport = <String>{};
    var outcomes = <ProductImportOutcome>[];
    String ? stopReason;
    for (var start = 0; start < importable.length; start += importChunkSize) {
      var chunk = [
        for (var i = start; i < importable.length && i < start + importChunkSize; i++)
          _ImportWrite(index: i, row: importable[i]),
      ];
      var reason = stopReason;
      if (reason == null) {
        stopReason = await _importChunk(chunk, stamp: stamp, startedAt: startedAt, skusInImport: skusInImport);
      } else {
        for (var write in chunk) {
          write.fail(_notAttempted(reason));
        }
      }
      outcomes.addAll(chunk.map((write) => write.outcome));
      onProgress?.call(outcomes.length, importable.length);
    }
    return Right(ProductImportResult(outcomes));
  }

  /// Saves one chunk. Returns why the rest of the import cannot be attempted
  /// (no connection, signed out, quota), or null.
  Future<String ?> _importChunk(
    List<_ImportWrite> chunk, {
    required Map<String, dynamic> stamp,
    required DateTime startedAt,
    required Set<String> skusInImport,
  }) async {
    for (var write in chunk) {
      var errors = ProductDraftValidator.validate(write.draft);
      if (errors.isNotEmpty) {
        write.fail(errors.values.first);
      } else if (!AdminIds.isValid(write.draft.productId)) {
        write.fail(_productMissing);
      } else if (!skusInImport.add(write.sku)) {
        write.fail('SKU "${write.sku}" is in more than one row of this import. Use each SKU in one row only.');
      }
    }

    // The SKUs are looked up again on the server right before writing, so a
    // product added or changed since the preview is never duplicated or
    // overwritten. Offline, the lookup fails and stops the import.
    var pending = chunk.where((write) => write.pending).toList();
    if (pending.isEmpty) return null;
    var owners = <String, List<_SkuOwner>>{};
    String ? lookupError;
    (await guardAdmin(() => _skuOwners(pending.map((write) => write.sku))))
      .fold((message) => lookupError = message, (found) => owners = found);
    var lookupFailure = lookupError;
    if (lookupFailure != null) {
      for (var write in pending) {
        write.fail(lookupFailure);
      }
      return _stopsImport(lookupFailure) ? lookupFailure : null;
    }

    for (var write in pending) {
      var productId = write.draft.productId;
      var current = owners[write.sku] ?? const <_SkuOwner>[];
      // A create row whose own document already has the SKU was saved by an
      // earlier attempt; writing it again changes nothing.
      var other = current.where((owner) => owner.id != productId).firstOrNull;
      if (other != null) {
        write.fail('SKU "${write.sku}" now belongs to ${other.label}, saved after the preview. '
          'This row was not imported: check it and upload it again.');
      } else if (!write.isCreate && !current.any((owner) => owner.id == productId)) {
        write.fail('This product was deleted or its SKU was changed after the preview. '
          'Refresh the products and upload this row again.');
      } else {
        write.data = _importData(write, stamp: stamp, startedAt: startedAt);
      }
    }

    var ready = chunk.where((write) => write.pending).toList();
    if (ready.isEmpty) return null;
    String ? batchError;
    (await guardAdmin(() async {
      var batch = _firebase.firestore.batch();
      for (var write in ready) {
        var ref = _firebase.products.doc(write.draft.productId);
        if (write.isCreate) {
          batch.set(ref, write.data!);
        } else {
          batch.update(ref, write.data!);
        }
      }
      await batch.commit();
    })).fold((message) => batchError = message, (_) {});
    var batchFailure = batchError;
    if (batchFailure == null) {
      for (var write in ready) {
        write.succeed();
      }
      return null;
    }
    if (_stopsImport(batchFailure)) {
      for (var write in ready) {
        write.fail(batchFailure);
      }
      return batchFailure;
    }

    // A batch fails as a whole when one row is refused (e.g. by the rules),
    // so retry row by row and let only the bad rows fail.
    for (var write in ready) {
      String ? rowError;
      (await guardAdmin(() async {
        var ref = _firebase.products.doc(write.draft.productId);
        if (write.isCreate) {
          await ref.set(write.data!);
        } else {
          await ref.update(write.data!);
        }
      })).fold((message) => rowError = message, (_) {});
      var rowFailure = rowError;
      if (rowFailure == null) {
        write.succeed();
        continue;
      }
      write.fail(rowFailure);
      if (_stopsImport(rowFailure)) {
        for (var rest in ready.where((other) => other.pending)) {
          rest.fail(_notAttempted(rowFailure));
        }
        return rowFailure;
      }
    }
    return null;
  }

  /// What a row saves: a new product with every field, or only the changed
  /// fields of an existing one (plus its id and normalised SKU), so a change
  /// made meanwhile to another field, e.g. the stock, is kept.
  Map<String, dynamic> _importData(
    _ImportWrite write, {
    required Map<String, dynamic> stamp,
    required DateTime startedAt,
  }) {
    if (write.isCreate) {
      // One millisecond apart in file order, so newest-first lists show the
      // file's first row first.
      var createdDate = Timestamp.fromDate(startedAt.subtract(Duration(milliseconds: write.index)));
      var model = AdminProductModel.fromDraft(write.draft.copyWith(salesNumber: 0), now: createdDate);
      return {...model.toMap(), ...stamp};
    }
    var map = AdminProductModel.fromDraft(write.draft).toMap();
    var changes = write.row.changes;
    if (changes.isEmpty) return {...map, ...stamp};
    return {
      'productId': map['productId'],
      'sku': map['sku'],
      for (var field in changes) _documentKeys[field]!: map[_documentKeys[field]!],
      ...stamp,
    };
  }

  /// Document field of every import column.
  static const _documentKeys = <ProductImportField, String>{
    ProductImportField.sku: 'sku',
    ProductImportField.title: 'title',
    ProductImportField.category: 'categoryId',
    ProductImportField.subcategory: 'subcategoryId',
    ProductImportField.gender: 'gender',
    ProductImportField.price: 'price',
    ProductImportField.discountedPrice: 'discountedPrice',
    ProductImportField.stock: 'stock',
    ProductImportField.sizes: 'sizes',
    ProductImportField.colors: 'colors',
    ProductImportField.images: 'images',
    ProductImportField.description: 'description',
    ProductImportField.hidden: 'archived',
  };

  /// Products whose `sku` is one of [skus], by SKU, as the server has them.
  Future<Map<String, List<_SkuOwner>>> _skuOwners(Iterable<String> skus) async {
    var unique = skus.toSet().toList();
    var owners = <String, List<_SkuOwner>>{};
    for (var start = 0; start < unique.length; start += _maxWhereIn) {
      var values = unique.sublist(start, min(start + _maxWhereIn, unique.length));
      var snapshot = await _firebase.products.where('sku', whereIn: values).get(_fromServer);
      for (var doc in snapshot.docs) {
        var sku = doc.data()['sku'];
        if (sku is String) owners.putIfAbsent(sku, () => []).add(_SkuOwner.of(doc));
      }
    }
    return owners;
  }

  /// Failures after which the next rows would fail the same way.
  static bool _stopsImport(String message) {
    return message == AdminErrorMessages.noResponse ||
      message == AdminErrorMessages.timeout ||
      message == AdminErrorMessages.unavailable ||
      message == AdminErrorMessages.sessionExpired ||
      message == AdminErrorMessages.quotaExceeded;
  }

  /// Message for the rows not attempted after the import stopped for [reason].
  static String _notAttempted(String reason) {
    if (reason == AdminErrorMessages.sessionExpired || reason == AdminErrorMessages.quotaExceeded) return reason;
    return 'Not imported: Firebase stopped responding. Check your connection and upload the file again. '
      'Products already saved are matched by their SKU, so nothing is created twice.';
  }

  // --------------------------------------------------------------- Images

  /// Uploads through [AdminImageUploader] (Cloudinary when configured,
  /// otherwise Firebase Storage) and returns the image URL.
  Future<Either<String, String>> _uploadImage({
    required String folder,
    required Uint8List bytes,
    required String fileName,
  }) {
    return AdminImageUploader(_firebase, _imageHost).upload(folder: folder, bytes: bytes, fileName: fileName);
  }

  /// Best effort: deletes the images among [urls] that live in this
  /// project's bucket under [prefix] and that no other product or category
  /// still uses. Never touches anything outside [prefix]; failures are
  /// logged and ignored (the document is already deleted).
  Future<void> _deleteImages(Iterable<String> urls, String prefix) async {
    var bucket = _firebase.storageBucketOrNull();
    if (bucket == null) return;
    for (var url in urls) {
      var location = AdminStorage.parseUrl(url);
      if (location == null || location.bucket != bucket) continue;
      if (!AdminStorage.isUnder(location.path, prefix)) continue;
      try {
        if (await _isImageStillUsed(url)) continue;
        await _firebase.storage.ref(location.path).delete();
      } catch (error) {
        debugPrint('Admin: could not delete image ${location.path}: $error');
      }
    }
  }

  /// True when another product or category still shows [url] (an admin can
  /// paste the URL of an existing image).
  Future<bool> _isImageStillUsed(String url) async {
    var products = await _firebase.products.where('images', arrayContains: url).limit(1).get();
    if (products.docs.isNotEmpty) return true;
    var categories = await _firebase.categories.where('image', isEqualTo: url).limit(1).get();
    return categories.docs.isNotEmpty;
  }
}

/// A product that has a given SKU.
class _SkuOwner {
  final String id;
  final String title;

  const _SkuOwner(this.id, this.title);

  factory _SkuOwner.of(DocumentSnapshot<Map<String, dynamic>> doc) {
    var title = doc.data()?['title'];
    return _SkuOwner(doc.id, title is String ? title.trim() : '');
  }

  /// '"Blue Shirt"', or 'another product' when it has no title.
  String get label => title.isEmpty ? 'another product' : '"$title"';
}

/// One importable row while it is being saved.
class _ImportWrite {
  /// Position among the imported rows (file order).
  final int index;
  final ProductImportRow row;

  /// What is written once the row passed every check.
  Map<String, dynamic> ? data;
  String ? _error;
  bool _done = false;

  _ImportWrite({required this.index, required this.row});

  ProductDraft get draft => row.draft!;

  bool get isCreate => row.action == ProductImportAction.create;

  String get sku => ProductDraftValidator.normalizeSku(draft.sku);

  bool get pending => !_done;

  void succeed() => _done = true;

  void fail(String message) {
    _error = message;
    _done = true;
  }

  ProductImportOutcome get outcome => ProductImportOutcome(
    rowNumber: row.rowNumber,
    sku: sku,
    title: draft.title.trim(),
    action: row.action,
    productId: draft.productId,
    error: _done ? _error : 'Not imported.',
  );
}
