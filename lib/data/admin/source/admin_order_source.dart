import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../helpers/admin_ids.dart';
import '../models/admin_order_model.dart';
import '../models/admin_user_model.dart';
import 'admin_firebase.dart';

/// Order and customer reads shared by the order and dashboard repositories.
/// Methods throw on failure; the repositories turn errors into messages.
class AdminOrderSource {
  final AdminFirebase _firebase;

  const AdminOrderSource(this._firebase);

  /// Every order of the business (`Businesses/{bid}/Orders`, listed
  /// directly), newest first, without customer details.
  Future<List<AdminOrderEntity>> fetchAll() async {
    var snapshot = await _firebase.orders.get();
    return parseDocuments(snapshot.docs);
  }

  /// Orders of one customer (`where('userId', '==', userId)`), newest first.
  Future<List<AdminOrderEntity>> fetchForUser(String userId) async {
    var snapshot = await _firebase.ordersOf(userId).get();
    return parseDocuments(snapshot.docs);
  }

  /// One order, or null when it does not exist. The owner is the order's
  /// stored `userId`; [userId] is only used when that is missing.
  Future<AdminOrderEntity ?> fetchOne(String userId, String orderId) async {
    var doc = await _firebase.orders.doc(orderId).get();
    var data = doc.data();
    if (!doc.exists || data == null) return null;
    return AdminOrderModel.fromMap(userId: AdminOrderModel.ownerOf(data, fallback: userId), orderId: orderId, data: data);
  }

  /// The onOrderCreated Cloud Function's price check of
  /// `Businesses/{bid}/Orders/{orderId}` (admin-readable only; only written
  /// when Cloud Functions are deployed), or null when there is none. Only
  /// for single-order reads: one read, two when the fallback id is tried.
  /// Never throws: the check is extra information, so a missing or
  /// malformed document, missing permissions or a network failure leave it
  /// out instead of failing the order read.
  Future<OrderPriceAudit ?> fetchPriceAudit(String userId, String orderId) async {
    if (!AdminIds.isValid(userId) || !AdminIds.isValid(orderId)) return null;
    try {
      var audits = _firebase.orderAudits;
      var orderPath = _firebase.paths.order(orderId);
      var candidates = [orderId, AdminPriceAuditModel.fallbackId(userId: userId, orderId: orderId)];
      for (var id in candidates) {
        var doc = await audits.doc(id).get();
        var data = doc.data();
        if (!doc.exists || data == null) return null;
        if (AdminPriceAuditModel.isFor(data, userId: userId, orderId: orderId, expectedPath: orderPath)) {
          return AdminPriceAuditModel.fromMap(data);
        }
        // The document holds another order's check: try the fallback id.
      }
      return null;
    } catch (error) {
      debugPrint('Admin: could not read the price check of ${_firebase.paths.order(orderId)}: $error');
      return null;
    }
  }

  /// Every profile keyed by uid (one `Users` read), without deleted-account
  /// tombstones.
  Future<Map<String, AdminUserEntity>> fetchAllCustomers() async {
    var snapshot = await _firebase.users.get();
    return customersFrom(snapshot.docs);
  }

  /// Profiles of [userIds] keyed by uid; missing profiles and tombstones are
  /// left out.
  Future<Map<String, AdminUserEntity>> fetchCustomers(Iterable<String> userIds) async {
    var ids = userIds.where(AdminIds.isValid).toSet();
    var docs = await Future.wait(ids.map((id) => _firebase.users.doc(id).get()));
    return customersFrom(docs);
  }

  /// Orders of `Businesses/{bid}/Orders/{id}` documents, newest first; the
  /// owner is each order's `userId`. Unreadable documents are skipped and
  /// logged so one corrupt order cannot hide all the others.
  static List<AdminOrderEntity> parseDocuments(Iterable<DocumentSnapshot<Map<String, dynamic>>> docs) {
    var orders = <AdminOrderEntity>[];
    for (var doc in docs) {
      var data = doc.data();
      if (data == null) continue;
      try {
        orders.add(AdminOrderModel.fromMap(userId: AdminOrderModel.ownerOf(data), orderId: doc.id, data: data));
      } catch (error) {
        debugPrint('Admin: skipped order ${doc.reference.path} that cannot be read: $error');
      }
    }
    orders.sort(AdminOrderModel.compareNewestFirst);
    return orders;
  }

  static Map<String, AdminUserEntity> customersFrom(Iterable<DocumentSnapshot<Map<String, dynamic>>> docs) {
    var customers = <String, AdminUserEntity>{};
    for (var doc in docs) {
      var data = doc.data();
      if (!doc.exists || data == null || AdminUserModel.isTombstone(data)) continue;
      customers[doc.id] = AdminUserModel.fromMap(doc.id, data).toEntity();
    }
    return customers;
  }
}
