import 'dart:convert';
import 'dart:typed_data';

import 'package:babli_fashion/data/admin/source/admin_functions_gateway.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dartz/dartz.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// Uid of the signed-in admin in every repository test.
const adminUid = 'admin-1';

MockFirebaseAuth signedInAdmin() {
  return MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: adminUid, email: 'admin@babli.test'),
  );
}

MockFirebaseAuth signedOut() => MockFirebaseAuth();

/// Value of a Right; fails the test on a Left.
T valueOf<T>(Either<String, T> result) {
  return result.fold((error) => fail('Expected Right, got Left("$error")'), (value) => value);
}

/// Message of a Left; fails the test on a Right.
String errorOf<T>(Either<String, T> result) {
  return result.fold((error) => error, (value) => fail('Expected Left, got Right($value)'));
}

/// fake_cloud_firestore runs transaction writes without awaiting them; this
/// lets them finish before the test reads the database.
Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A callable invocation recorded by [FakeAdminFunctionsGateway].
class FunctionCall {
  final String name;
  final Map<String, dynamic> data;

  const FunctionCall(this.name, this.data);
}

/// Stands in for the admin Cloud Functions: records calls and returns
/// [results] (by function name) or throws [error].
class FakeAdminFunctionsGateway implements AdminFunctionsGateway {
  final calls = <FunctionCall>[];
  final Map<String, Map<String, dynamic>> results = {};
  Object ? error;

  @override
  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) async {
    calls.add(FunctionCall(name, Map.of(data)));
    var failure = error;
    if (failure != null) throw failure;
    return results[name] ?? <String, dynamic>{};
  }
}

/// FirebaseFunctionsException's constructor is protected.
class TestFunctionsException extends FirebaseFunctionsException {
  TestFunctionsException(String code, [String message = ''])
    : super(code: code, message: message);
}

/// A device that cannot reach Firestore. Collection queries that may answer
/// from the offline copy return what this fake holds; queries that need the
/// server ([Source.server]) fail with "unavailable", as Firestore does.
/// Writes still go to the fake, so tests can check that nothing was written.
class OfflineFirestore extends FakeFirebaseFirestore {
  /// Server-only queries that failed.
  int serverReads = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => _OfflineCollection(this, super.collection(path));
}

// ignore: subtype_of_sealed_class
class _OfflineQuery extends Fake implements Query<Map<String, dynamic>> {
  final OfflineFirestore store;
  final Query<Map<String, dynamic>> query;

  _OfflineQuery(this.store, this.query);

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions ? options]) async {
    if (options?.source == Source.server) {
      store.serverReads++;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: 'The client is offline.');
    }
    return query.get(options);
  }

  @override
  Query<Map<String, dynamic>> limit(int limit) => _OfflineQuery(store, query.limit(limit));

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object ? isEqualTo,
    Object ? isNotEqualTo,
    Object ? isLessThan,
    Object ? isLessThanOrEqualTo,
    Object ? isGreaterThan,
    Object ? isGreaterThanOrEqualTo,
    Object ? arrayContains,
    Iterable<Object?> ? arrayContainsAny,
    Iterable<Object?> ? whereIn,
    Iterable<Object?> ? whereNotIn,
    bool ? isNull,
  }) {
    return _OfflineQuery(store, query.where(
      field,
      isEqualTo: isEqualTo,
      isNotEqualTo: isNotEqualTo,
      isLessThan: isLessThan,
      isLessThanOrEqualTo: isLessThanOrEqualTo,
      isGreaterThan: isGreaterThan,
      isGreaterThanOrEqualTo: isGreaterThanOrEqualTo,
      arrayContains: arrayContains,
      arrayContainsAny: arrayContainsAny,
      whereIn: whereIn,
      whereNotIn: whereNotIn,
      isNull: isNull,
    ));
  }
}

// ignore: subtype_of_sealed_class
class _OfflineCollection extends _OfflineQuery implements CollectionReference<Map<String, dynamic>> {
  final CollectionReference<Map<String, dynamic>> collection;

  _OfflineCollection(OfflineFirestore store, this.collection) : super(store, collection);

  @override
  DocumentReference<Map<String, dynamic>> doc([String ? path]) => collection.doc(path);
}

/// A `Products` document as the seed script and the admin app write it.
Map<String, dynamic> productDoc(
  String id, {
  String title = 'Classic T-Shirt',
  String categoryId = 'men',
  double price = 999,
  double discountedPrice = 0,
  int salesNumber = 10,
  int gender = 1,
  DateTime ? created,
  List<String> ? images,
  Map<String, dynamic> extra = const {},
}) {
  return {
    'productId': id,
    'title': title,
    'categoryId': categoryId,
    'price': price,
    'discountedPrice': discountedPrice,
    'salesNumber': salesNumber,
    'gender': gender,
    'createdDate': Timestamp.fromDate(created ?? DateTime(2026, 10, 1)),
    'images': images ?? ['https://picsum.photos/seed/${id}a/600/600'],
    'sizes': ['S', 'M', 'L'],
    'colors': [
      {'title': 'Black', 'rgb': [0, 0, 0]},
    ],
    ...extra,
  };
}

/// One line of `products[]` in an order, as checkout writes it.
Map<String, dynamic> orderLine({
  String productId = 'p1',
  int quantity = 2,
  double price = 999,
  double total = 1398,
  String id = 'cart-1',
}) {
  return {
    'productId': productId,
    'productTitle': 'Classic T-Shirt',
    'productQuantity': quantity,
    'productColor': 'Black',
    'productSize': 'M',
    'productPrice': price,
    'totalPrice': total,
    'productImage': 'https://picsum.photos/seed/${productId}a/600/600',
    'createdDate': DateTime(2026, 10, 1).toString(),
    'id': id,
  };
}

/// An order exactly as checkout writes it (no status, code or timeline).
Map<String, dynamic> checkoutOrder({
  required DateTime createdDate,
  double lineTotal = 1398,
  Map<String, dynamic> extra = const {},
}) {
  return {
    'products': [orderLine(total: lineTotal)],
    'createdDate': createdDate.toString(),
    'itemCount': 1,
    'totalPrice': lineTotal,
    'shippingAddress': '12 MG Road, Pune 411001',
    ...extra,
  };
}

/// Small byte payloads with real file signatures.
class TestImages {
  static final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]);
  static final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00]);
  static final gif = Uint8List.fromList(ascii.encode('GIF89a') + [0x01, 0x00]);
  static final webp = Uint8List.fromList(ascii.encode('RIFF') + [0x24, 0x00, 0x00, 0x00] + ascii.encode('WEBPVP8 '));
  static final heic = Uint8List.fromList([0x00, 0x00, 0x00, 0x18] + ascii.encode('ftypheic') + [0x00, 0x00]);
  static final svg = Uint8List.fromList(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"></svg>'));
  static final unknown = Uint8List.fromList([0x01, 0x02, 0x03, 0x04]);
}
