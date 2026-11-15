import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';

import '../../../core/firestore/firestore_paths.dart';

abstract class CategoryFirebaseService {

  Future<Either> getCategories();

  /// `Settings/home`'s data, or null when it does not exist.
  Future<Either> getHomeSettings();
}

class CategoryFirebaseServiceImpl extends CategoryFirebaseService {

  final FirebaseFirestore ? _firestore;
  final FirestorePaths _paths;

  /// The default Firestore is resolved on first use, so creating the service
  /// never touches Firebase.
  CategoryFirebaseServiceImpl({FirebaseFirestore ? firestore, FirestorePaths ? paths})
    : _firestore = firestore,
      _paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future < Either > getCategories() async {
    try {
      var categories = await _db.collection(_paths.categories).get();
      return Right(
        categories.docs.map((e) => e.data()).toList()
      );
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future<Either> getHomeSettings() async {
    try {
      var doc = await _db.doc(_paths.homeSettings).get();
      return Right(doc.data());
    } catch (e) {
      return const Left('Please try again');
    }
  }

}
