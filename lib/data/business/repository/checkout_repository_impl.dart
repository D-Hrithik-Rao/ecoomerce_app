import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/business/repository/business_repositories.dart';
import '../../../domain/order/entities/checkout_quote.dart';

/// Builds the checkout quote from `Settings/store` and `Integrations/cod`,
/// the same documents `OrderFirebaseServiceImpl.loadFees` reads.
class CheckoutRepositoryImpl extends CheckoutRepository {
  final FirebaseFirestore ? _firestore;
  final FirestorePaths _paths;

  CheckoutRepositoryImpl({FirebaseFirestore ? firestore, FirestorePaths ? paths})
    : _firestore = firestore,
      _paths = paths ?? const FirestorePaths.fromEnvironment();

  @override
  Future<CheckoutQuote> getQuote(double subtotal) async {
    var results = await Future.wait([
      _read(_paths.storeSettings),
      _read(_paths.integration('cod')),
    ]);
    var store = results[0];
    var cod = results[1];
    return CheckoutQuote.fromDocuments(
      subtotal,
      storeSettings: store.data,
      cod: cod.data,
      // A missing document is an answer (default shipping, COD off); a
      // failed read is not: checkout then offers a retry.
      storeKnown: store.read,
      codKnown: cod.read,
    );
  }

  Future<({bool read, Map<String, dynamic> ? data})> _read(String path) async {
    try {
      var db = _firestore ?? FirebaseFirestore.instance;
      var doc = await db.doc(path).get().timeout(const Duration(seconds: 10));
      return (read: true, data: doc.data());
    } catch (_) {
      return (read: false, data: null);
    }
  }
}
