import 'package:babli_fashion/core/firestore/firestore_paths.dart';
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

  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirebaseStorage ? _storage;
  AdminFunctionsGateway ? _functions;

  /// Every collection path and image folder (under `Businesses/{bid}`).
  final FirestorePaths paths;

  AdminFirebase({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirebaseStorage ? storage,
    AdminFunctionsGateway ? functions,
    FirestorePaths ? paths,
  }) : _firestore = firestore,
       _auth = auth,
       _storage = storage,
       _functions = functions,
       paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get firestore => _firestore ?? FirebaseFirestore.instance;

  FirebaseAuth get auth => _auth ?? FirebaseAuth.instance;

  FirebaseStorage get storage => _storage ?? FirebaseStorage.instance;

  AdminFunctionsGateway get functions => _functions ??= FirebaseAdminFunctionsGateway();

  CollectionReference<Map<String, dynamic>> get users => firestore.collection(paths.users);

  CollectionReference<Map<String, dynamic>> get products => firestore.collection(paths.products);

  CollectionReference<Map<String, dynamic>> get categories => firestore.collection(paths.categories);

  CollectionReference<Map<String, dynamic>> get ages => firestore.collection(paths.ages);

  CollectionReference<Map<String, dynamic>> get banners => firestore.collection(paths.banners);

  /// Price checks of the onOrderCreated function (admin-readable only).
  CollectionReference<Map<String, dynamic>> get orderAudits => firestore.collection(paths.orderAudits);

  /// Every order of the business (admins may list it directly; there are
  /// no collection-group queries).
  CollectionReference<Map<String, dynamic>> get orders => firestore.collection(paths.orders);

  /// The orders of one customer.
  Query<Map<String, dynamic>> ordersOf(String userId) => orders.where('userId', isEqualTo: userId);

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
