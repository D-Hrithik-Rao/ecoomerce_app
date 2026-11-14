import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/admin/bulk/product_import_mapping.dart';
import '../../../domain/admin/repository/admin_repositories.dart';
import '../helpers/admin_errors.dart';
import '../source/admin_firebase.dart';

/// `Businesses/{bid}/Settings/importMapping`: the bulk upload's column
/// matching for this business's ERP export. Admins of the business read and
/// write it (firestore.rules validImportMapping: exactly
/// [ProductImportMapping.toMap] plus `updatedAt` / `updatedBy`, only while
/// the business is active). It is a convenience, not a fee or payment
/// setting, so no AuditLog entry is written (MULTI_BUSINESS_SPEC.md §0.1).
class ProductImportMappingRepositoryImpl extends ProductImportMappingRepository {
  final AdminFirebase _firebase;

  ProductImportMappingRepositoryImpl({FirebaseFirestore ? firestore, FirebaseAuth ? auth, FirestorePaths ? paths})
    : _firebase = AdminFirebase(firestore: firestore, auth: auth, paths: paths);

  DocumentReference<Map<String, dynamic>> get _doc => _firebase.firestore.doc(_firebase.paths.importMapping);

  @override
  Future<Either<String, ProductImportMapping ?>> getMapping() {
    return guardAdmin(() async {
      var snapshot = await _doc.get();
      return ProductImportMapping.fromMap(snapshot.data());
    });
  }

  @override
  Future<Either<String, ProductImportMapping>> saveMapping(ProductImportMapping mapping) {
    return guardAdmin(() async {
      var stamp = _firebase.adminStamp();
      // set() replaces the whole document, so no entry of an older mapping
      // is left behind.
      await _doc.set({...mapping.toMap(), ...stamp});
      return mapping;
    });
  }
}
