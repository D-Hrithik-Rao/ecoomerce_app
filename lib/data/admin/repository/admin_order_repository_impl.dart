import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/data/order/models/order_status.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';

import '../helpers/admin_errors.dart';
import '../helpers/admin_ids.dart';
import '../models/admin_order_model.dart';
import '../source/admin_firebase.dart';
import '../source/admin_order_source.dart';

/// Orders written by the existing checkout at `Users/{uid}/Orders/{id}`.
/// Admins only move the status forward; items, prices and addresses stay as
/// the customer placed them.
class AdminOrderRepositoryImpl extends AdminOrderRepository {
  static const _orderMissing = 'This order no longer exists.';

  final AdminFirebase _firebase;
  final AdminOrderSource _source;

  AdminOrderRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirestorePaths ? paths,
  }) : this._(AdminFirebase(firestore: firestore, auth: auth, paths: paths));

  AdminOrderRepositoryImpl._(AdminFirebase firebase)
    : _firebase = firebase,
      _source = AdminOrderSource(firebase);

  @override
  Future<Either<String, List<AdminOrderEntity>>> getOrders() {
    return guardAdmin(() async {
      var results = await Future.wait<Object>([
        _source.fetchAll(),
        _source.fetchAllCustomers(),
      ]);
      return AdminOrderModel.withCustomers(
        results[0] as List<AdminOrderEntity>,
        results[1] as Map<String, AdminUserEntity>,
      );
    });
  }

  @override
  Future<Either<String, List<AdminOrderEntity>>> getUserOrders(String userId) async {
    if (!AdminIds.isValid(userId)) return const Left('This customer no longer exists.');
    return guardAdmin(() async {
      var results = await Future.wait<Object>([
        _source.fetchForUser(userId),
        _source.fetchCustomers([userId]),
      ]);
      return AdminOrderModel.withCustomers(
        results[0] as List<AdminOrderEntity>,
        results[1] as Map<String, AdminUserEntity>,
      );
    });
  }

  @override
  Future<Either<String, AdminOrderEntity>> getOrder({
    required String userId,
    required String orderId,
  }) async {
    if (!AdminIds.isValid(userId) || !AdminIds.isValid(orderId)) return const Left(_orderMissing);
    return guardAdmin(() async {
      var results = await Future.wait<Object?>([
        _source.fetchOne(userId, orderId),
        _source.fetchCustomers([userId]),
        // Never fails; null when there is no readable price check.
        _source.fetchPriceAudit(userId, orderId),
      ]);
      var order = results[0] as AdminOrderEntity?;
      if (order == null) throw const AdminDataException(_orderMissing);
      var joined = AdminOrderModel.withCustomers([order], results[1] as Map<String, AdminUserEntity>).first;
      return joined.copyWith(priceAudit: results[2] as OrderPriceAudit?);
    });
  }

  @override
  Future<Either<String, AdminOrderEntity>> updateStage(
    AdminOrderEntity order,
    OrderStage next, {
    String ? cancelReason,
  }) async {
    if (!AdminIds.isValid(order.userId) || !AdminIds.isValid(order.orderId)) {
      return const Left(_orderMissing);
    }
    var reason = cancelReason?.trim() ?? '';
    if (next == OrderStage.cancelled && reason.isEmpty) {
      return const Left('Enter a reason for cancelling the order.');
    }
    if (reason.length > 500) {
      return const Left('Keep the cancellation reason under 500 characters.');
    }

    return guardAdmin(() async {
      var stamp = _firebase.adminStamp();
      var ref = _firebase.ordersOf(order.userId).doc(order.orderId);
      // The price check is written once when the order is created, so it is
      // read alongside the update. fetchPriceAudit never fails; when it finds
      // nothing readable the check the caller already had is kept.
      var priceAudit = _source.fetchPriceAudit(order.userId, order.orderId);

      // The transaction re-reads the order, so the transition is checked
      // against the stored status even if another admin changed it since the
      // list was loaded.
      var updated = await _firebase.firestore.runTransaction((transaction) async {
        var snapshot = await transaction.get(ref);
        var data = snapshot.data();
        if (!snapshot.exists || data == null) throw const AdminDataException(_orderMissing);

        var stored = AdminOrderModel.fromMap(userId: order.userId, orderId: order.orderId, data: data);
        var current = stored.stage;
        // firestore.rules check transitions from the stored `status` (missing
        // = placed). Documents edited by hand can disagree with what the app
        // derives, and the rules would refuse with a bare permission error.
        var rawStatus = data['status'];
        if (rawStatus != null && !stored.hasStoredStatus) {
          throw AdminDataException('This order has an unknown status "$rawStatus". Correct it in the Firebase console first.');
        }
        if (!stored.hasStoredStatus && current != OrderStage.placed) {
          throw AdminDataException(
            "This order's timeline says ${current.label} but its status was never saved. "
            'Set its status field in the Firebase console first.');
        }
        if (current == next) {
          throw AdminDataException('This order is already ${next.label.toLowerCase()}.');
        }
        if (!OrderStageFlow.canTransition(current, next)) {
          var changed = current != order.stage
            ? 'This order was changed to ${current.label} in the meantime. '
            : '';
          throw AdminDataException('${changed}Cannot change status from ${current.label} to ${next.label}.');
        }

        var now = Timestamp.now();
        var createdAt = stored.createdAt;
        var timeline = OrderStageFlow.timelineFor(
          next,
          current: stored.timeline,
          now: now,
          createdAt: createdAt == null ? now : Timestamp.fromDate(createdAt),
        );
        // stored.code is the stored code, or the expected code derived from
        // the document id while the order has none.
        var storedCode = data['code'];
        var stampCode = storedCode is! String || storedCode.isEmpty;
        var code = stored.code;

        transaction.update(ref, {
          'status': next.value,
          'orderStatus': timeline.map((step) => step.fromEntity().toMap()).toList(),
          // The rules only allow setting the code once, to this value.
          if (stampCode) 'code': code,
          // The rules require a reason when cancelling and forbid it otherwise.
          if (next == OrderStage.cancelled) 'cancelReason': reason,
          ...stamp,
        });

        return stored.copyWith(
          code: code,
          stage: next,
          hasStoredStatus: true,
          updatedAt: now.toDate(),
          timeline: timeline,
          cancelReason: next == OrderStage.cancelled ? reason : null,
          customerName: order.customerName,
          customerEmail: order.customerEmail,
        );
      });
      return updated.copyWith(priceAudit: (await priceAudit) ?? order.priceAudit);
    });
  }
}
