import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/product/entities/product.dart';
import '../models/product.dart';

abstract class ProductFirebaseService {
  Future<Either> getTopSelling();
  Future<Either> getNewIn();
  Future<Either> getProductsByCategoryId(String categoryId);
  Future<Either> getProductsByTitle(String title);
  Future<Either> addOrRemoveFavoriteProduct(ProductEntity product);
  Future<bool> isFavorite(String productId);
  Future<Either> getFavoritesProducts();
}

class ProductFirebaseServiceImpl extends ProductFirebaseService {

  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirestorePaths _paths;

  /// Defaults are resolved on first use, so creating the service never
  /// touches Firebase.
  ProductFirebaseServiceImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirestorePaths ? paths,
  }) : _firestore = firestore,
       _auth = auth,
       _paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  User ? get _currentUser => (_auth ?? FirebaseAuth.instance).currentUser;

  CollectionReference<Map<String, dynamic>> get _products => _db.collection(_paths.products);

  /// Favorites of the signed-in user; throws when nobody is signed in.
  CollectionReference<Map<String, dynamic>> _favorites() => _db.collection(_paths.favorites(_currentUser!.uid));

  /// Archived products are kept for admins but hidden from store listings.
  List<Map<String, dynamic>> _visibleInStore(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    return docs.map((e) => e.data()).where((data) => data['archived'] != true).toList();
  }

  @override
  Future < Either > getTopSelling() async {
    try {
      var returnedData = await _products.where(
        'salesNumber',
        isGreaterThanOrEqualTo: 20
      ).get();
      return Right(_visibleInStore(returnedData.docs));
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future<Either> getNewIn() async {
     try {
      var returnedData = await _products.where(
        'createdDate',
        isGreaterThanOrEqualTo: DateTime(2024,07,25)
      ).get();
      return Right(_visibleInStore(returnedData.docs));
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }


  @override
  Future<Either> getProductsByCategoryId(String categoryId) async {
     try {
      var returnedData = await _products.where(
        'categoryId',
        isEqualTo: categoryId
      ).get();
      return Right(_visibleInStore(returnedData.docs));
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future<Either> getProductsByTitle(String title) async {
     try {
      var returnedData = await _products.where(
        'title',
        isGreaterThanOrEqualTo: title,
       )
      .get();
      return Right(_visibleInStore(returnedData.docs));
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future < Either > addOrRemoveFavoriteProduct(ProductEntity product) async {
    try {
      var favorites = _favorites();
      var products = await favorites.where(
        'productId', isEqualTo: product.productId
      ).get();

      if (products.docs.isNotEmpty) {
        await products.docs.first.reference.delete();
        return const Right(false);
      } else {
        await favorites.add(
          product.fromEntity().toMap()
        );
        return const Right(true);
      }

    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future < bool > isFavorite(String productId) async {
    try {
      var products = await _favorites().where(
        'productId', isEqualTo: productId
      ).get();

      if (products.docs.isNotEmpty) {
        return true;
      } else {
        return false;
      }

    } catch (e) {
      return false;
    }
  }

  @override
  Future < Either > getFavoritesProducts() async {
    try {
      var returnedData = await _favorites().get();
      return Right(returnedData.docs.map((e) => e.data()).toList());
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }


}
