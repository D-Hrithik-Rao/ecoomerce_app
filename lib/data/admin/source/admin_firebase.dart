import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../helpers/admin_errors.dart';
import 'admin_functions_gateway.dart';

/// Firebase access shared by the admin repositories. Every dependency can be
/// injected (tests use fake_cloud_firestore, firebase_auth_mocks,
/// firebase_storage_mocks and a fake [AdminFunctionsGateway]); the defaults
/// are resolved on first use, so creating a repository, e.g. when it is
/// registered in get_it, never touches Firebase.
class AdminFirebase {

  // The existing collections of the customer app.
  static const usersCollection = 'Users';
  static const ordersCollection = 'Orders';
  static const productsCollection = 'Products';
  static const categoriesCollection = 'Categories';
  static const agesCollection = 'Ages';
  static const bannersCollection = 'Banners';

  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirebaseStorage ? _storage;
  AdminFunctionsGateway ? _functions;

  AdminFirebase({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirebaseStorage ? storage,
    AdminFunctionsGateway ? functions,
  }) : _firestore = firestore,
       _auth = auth,
       _storage = storage,
       _functions = functions;

  FirebaseFirestore get firestore => _firestore ?? FirebaseFirestore.instance;

  FirebaseAuth get auth => _auth ?? FirebaseAuth.instance;

  FirebaseStorage get storage => _storage ?? FirebaseStorage.instance;

  AdminFunctionsGateway get functions => _functions ??= FirebaseAdminFunctionsGateway();

  CollectionReference<Map<String, dynamic>> get users => firestore.collection(usersCollection);

  CollectionReference<Map<String, dynamic>> get products => firestore.collection(productsCollection);

  CollectionReference<Map<String, dynamic>> get categories => firestore.collection(categoriesCollection);

  CollectionReference<Map<String, dynamic>> get ages => firestore.collection(agesCollection);

  CollectionReference<Map<String, dynamic>> get banners => firestore.collection(bannersCollection);

  /// Every `Orders` collection (collection group; admin-only in the rules).
  Query<Map<String, dynamic>> get allOrders => firestore.collectionGroup(ordersCollection);

  CollectionReference<Map<String, dynamic>> ordersOf(String userId) {
    return users.doc(userId).collection(ordersCollection);
  }

  /// Uid of the signed-in admin, or null when signed out.
  String ? get currentUserId => auth.currentUser?.uid;

  /// `updatedAt` (server time) and `updatedBy` (the signed-in admin's uid),
  /// which firestore.rules require on every admin write.
  Map<String, dynamic> adminStamp() {
    var uid = currentUserId;
    if (uid == null || uid.isEmpty) {
      throw const AdminDataException(AdminErrorMessages.sessionExpired);
    }
    return {
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    };
  }

  /// The configured Storage bucket, or null when Storage is not set up.
  String ? storageBucketOrNull() {
    try {
      var bucket = storage.bucket;
      return bucket.isEmpty ? null : bucket;
    } catch (_) {
      return null;
    }
  }
}
