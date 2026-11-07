import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/order/entities/order_stage.dart';
import '../../../domain/order/order_fees.dart';
import '../../../domain/order/entities/checkout_quote.dart';
import '../../../domain/order/order_stage_flow.dart';
import '../models/add_to_cart_req.dart';
import '../models/order_registration_req.dart';
import '../models/order_status.dart';

abstract class OrderFirebaseService {

  Future<Either> addToCart(AddToCartReq addToCartReq);
  Future<Either> getCartProducts();
  Future<Either> removeCartProduct(String id);
  Future<Either> orderRegistration(OrderRegistrationReq order);
  Future<Either> getOrders();

}

class OrderFirebaseServiceImpl extends OrderFirebaseService {

  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirestorePaths _paths;

  /// Defaults are resolved on first use, so creating the service never
  /// touches Firebase.
  OrderFirebaseServiceImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirestorePaths ? paths,
  }) : _firestore = firestore,
       _auth = auth,
       _paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Uid of the signed-in user; throws when nobody is signed in (each
  /// method turns that into its usual error).
  String get _uid => (_auth ?? FirebaseAuth.instance).currentUser!.uid;

  @override
  Future<Either> addToCart(AddToCartReq addToCartReq) async {
    try {
      await _db.collection(_paths.cart(_uid)).add(
        addToCartReq.toMap()
      );
      return const Right(
        'Add to cart was successfully'
      );
    } on FirebaseException catch(e){
      // The security rules refuse cart writes for deactivated accounts.
      if (e.code == 'permission-denied') {
        return const Left("Your account can't use the cart right now. Please contact support.");
      }
      return const Left(
        'Please try again.'
      );
    } catch(e){
      return const Left(
        'Please try again.'
      );
    }
  }

  @override
  Future<Either> getCartProducts() async {
    try {
      var returnedData = await _db.collection(_paths.cart(_uid)).get();

      List<Map> products = [];
      for(var item in returnedData.docs){
        var data = item.data();
        data.addAll({'id' : item.id});
        products.add(data);
      }
      return Right(products);
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }

  @override
  Future<Either> removeCartProduct(String id) async {
    try {
      await _db.doc(_paths.cartItem(_uid, id)).delete();
      return const Right('Product removed successfully');
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }

  /// Creates `Businesses/{bid}/Orders/{autoId}` with exactly the 14 keys
  /// firestore.rules accept (MULTI_BUSINESS_SPEC.md §0.1) and clears the
  /// ordered cart lines in the same batch, so the order and the cart change
  /// together or not at all.
  @override
  Future<Either> orderRegistration(OrderRegistrationReq order) async {
     try {
      var uid = _uid;
      var fees = order.fees ?? await loadFees(order.totalPrice);
      // The id is created first: the code is derived from it.
      var ref = _db.collection(_paths.orders).doc();
      var batch = _db.batch();
      batch.set(ref, orderDocument(order, orderId: ref.id, uid: uid, businessId: _paths.businessId, fees: fees));
      for (var item in order.products) {
        batch.delete(_db.doc(_paths.cartItem(uid, item.id)));
      }
      await batch.commit();

      return const Right('Order registered successfully');
    } on FeesUnavailable {
      return const Left(FeesUnavailable.message);
    } on FirebaseException catch (e) {
      // The rules refuse orders from restricted or deactivated accounts,
      // while the store is locked for everyone, and when cash on delivery is
      // not switched on.
      if (e.code == 'permission-denied') {
        // A lock takes effect in the app at the next session resolve: say
        // so when that is why (checkout then shows the unavailable page).
        if (await _storeClosedForEveryone()) return const Left(CheckoutQuote.storeClosed);
        return const Left("Your order can't be placed right now. Please contact support.");
      }
      return const Left(
        'Please try again'
      );
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }

  /// The order document checkout writes: today's 5 keys plus `userId`,
  /// `businessId`, `paymentMethod`, `shippingFee`, `codCharge`, `code`,
  /// `status`, `orderStatus` and `createdAt` (server time).
  static Map<String, dynamic> orderDocument(
    OrderRegistrationReq order, {
    required String orderId,
    required String uid,
    required String businessId,
    required OrderFees fees,
    Timestamp ? now,
  }) {
    return {
      ...order.toMap(),
      'userId': uid,
      'businessId': businessId,
      'paymentMethod': paymentMethodCod,
      'shippingFee': fees.shippingFee,
      'codCharge': fees.codCharge,
      'code': OrderStageFlow.codeFromOrderId(orderId),
      'status': OrderStage.placed.value,
      'orderStatus': OrderStageFlow.initialTimeline(now ?? Timestamp.now())
        .map((step) => step.fromEntity().toMap())
        .toList(),
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  Future<bool> _storeClosedForEveryone() async {
    try {
      var profile = (await _db.doc(_paths.publicProfile).get().timeout(const Duration(seconds: 6))).data();
      return profile?['status'] == 'locked' && profile?['lockMode'] == 'all';
    } catch (_) {
      return false;
    }
  }

  /// The only payment method in v1.
  static const paymentMethodCod = 'cod';

  /// Shipping from `Settings/store` (99 when it is missing) and the COD
  /// charge from `Integrations/cod` (0 when it is missing), for a request
  /// without the fees checkout showed. Throws [FeesUnavailable] when either
  /// can't be read: the order is not placed with made-up fees.
  Future<OrderFees> loadFees(double subtotal) async {
    var results = await Future.wait([
      _readFee(_paths.storeSettings),
      _readFee(_paths.integration('cod')),
    ]);
    return OrderFees(
      shippingFee: OrderFees.shippingFor(subtotal, results[0]),
      codCharge: OrderFees.codChargeFrom(results[1]),
    );
  }

  Future<Map<String, dynamic> ?> _readFee(String path) async {
    try {
      var doc = await _db.doc(path).get().timeout(const Duration(seconds: 10));
      return doc.data();
    } catch (_) {
      throw const FeesUnavailable();
    }
  }

  /// The signed-in customer's orders: `where('userId', '==', uid)`, the only
  /// order query the rules allow a shopper.
  @override
  Future<Either> getOrders() async {
     try {
      var returnedData = await _db.collection(_paths.orders).where('userId', isEqualTo: _uid).get();
      // The document id is used as a fallback order code.
      return Right(returnedData.docs.map((e) => {...e.data(), 'orderId': e.id}).toList());
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }

}

/// The fee documents could not be read, so the order was not placed.
class FeesUnavailable implements Exception {
  static const message = "Couldn't load the delivery charges. Check your connection and try again.";
  const FeesUnavailable();
}
