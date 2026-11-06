import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/repository/admin_order_repository_impl.dart';
import 'package:babli_fashion/data/order/models/order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

/// Records the path of every collection and document
/// reference the repository opens, so tests can check which data it reads.
class _RecordingFirestore extends FakeFirebaseFirestore {
  final opened = <String>[];

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    opened.add(path);
    return super.collection(path);
  }

  @override
  DocumentReference<Map<String, dynamic>> doc(String path) {
    opened.add(path);
    return super.doc(path);
  }
}

/// Rules of a project where admins cannot read `OrderAudits` (for example
/// rules that were not deployed yet); every other read and write is allowed.
const _auditsUnreadableRules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /Businesses/{bid} {
      match /Users/{document=**} {
        allow read, write: if true;
      }
      match /Orders/{document=**} {
        allow read, write: if true;
      }
      match /OrderAudits/{auditId} {
        allow write: if true;
      }
    }
  }
}''';

void main() {
  // Order ids: the code fallback is the first 8 characters, upper-cased.
  const placedId = 'aaaabbbbcccc1';
  const shippedId = 'ddddeeeeffff2';
  const deletedCustomerId = 'gggghhhhiiii3';
  const noProfileId = 'jjjjkkkkllll4';

  final placedAt = DateTime(2026, 10, 1, 9);
  final shippedOrderAt = DateTime(2026, 10, 10, 18);
  final checkedAt = DateTime(2026, 10, 1, 9, 0, 5);

  late _RecordingFirestore firestore;
  late AdminOrderRepositoryImpl repository;

  CollectionReference<Map<String, dynamic>> users() => firestore.collection('Businesses/babli/Users');

  CollectionReference<Map<String, dynamic>> audits() => firestore.collection('Businesses/babli/OrderAudits');

  DocumentReference<Map<String, dynamic>> orderRef(String uid, String id) {
    return firestore.collection('Businesses/babli/Orders').doc(id);
  }

  /// An `OrderAudits` document as the onOrderCreated Cloud Function writes it.
  Map<String, dynamic> auditDoc(String uid, String id, {
    bool matches = true,
    double ? expectedSubtotal = 1398,
    List<Map<String, dynamic>> issues = const [],
  }) {
    return {
      'userId': uid,
      'orderId': id,
      'orderPath': 'Businesses/babli/Orders/$id',
      'recordedTotal': 1398,
      'expectedSubtotal': expectedSubtotal,
      'matches': matches,
      'issues': issues,
      'lineCount': 1,
      'checkedAt': Timestamp.fromDate(checkedAt),
    };
  }

  /// Writes an order of [uid] as checkout does (with its `userId`).
  Future<void> putOrder(String uid, String id, Map<String, dynamic> data) {
    return orderRef(uid, id).set({...data, 'userId': uid});
  }

  /// A check whose `orderPath` names an order elsewhere (a legacy path).
  final otherOrdersCheck = {...auditDoc('u9', placedId), 'orderPath': 'Users/u9/Orders/$placedId'};

  Future<Map<String, dynamic>> orderData(String uid, String id) async => (await orderRef(uid, id).get()).data()!;

  Future<AdminOrderEntity> loadOrder(String uid, String id) async {
    return valueOf(await repository.getOrder(userId: uid, orderId: id));
  }

  Map<String, dynamic> step(String title, bool done, DateTime date) {
    return {'title': title, 'done': done, 'createdDate': Timestamp.fromDate(date)};
  }

  List<Map<String, dynamic>> stepsOf(Map<String, dynamic> data) {
    return (data['orderStatus'] as List).map((entry) => Map<String, dynamic>.from(entry as Map)).toList();
  }

  setUp(() async {
    firestore = _RecordingFirestore();
    repository = AdminOrderRepositoryImpl(firestore: firestore, auth: signedInAdmin());

    await users().doc('u1').set({
      'firstName': 'Zoe',
      'lastName': 'Adams',
      'email': 'zoe@example.com',
      'gender': 2,
      'age': '18 - 25',
      'image': null,
      'userId': 'u1',
    });
    // Deleted customer: tombstone without personal data.
    await users().doc('u2').set({
      'userId': 'u2',
      'accountStatus': 'deleted',
      'deletedAt': Timestamp.now(),
      'deletedBy': adminUid,
    });
    // u3 has an order but no profile document.

    await putOrder('u1', placedId, checkoutOrder(createdDate: placedAt));
    await putOrder('u1', shippedId, checkoutOrder(
      createdDate: shippedOrderAt,
      lineTotal: 2499,
      extra: {
        'status': 'shipped',
        'code': 'CUSTOM01',
        'orderStatus': [
          step('Order Placed', true, shippedOrderAt),
          step('Order Confirmed', true, DateTime(2026, 10, 11)),
          step('Shipped', true, DateTime(2026, 10, 12)),
          step('Delivered', false, shippedOrderAt),
        ],
      },
    ));
    await putOrder('u2', deletedCustomerId, checkoutOrder(createdDate: DateTime(2026, 10, 5)));
    await putOrder('u3', noProfileId, {...checkoutOrder(createdDate: DateTime(2026, 10, 7)), 'createdDate': 'not a date'});

    // Orders outside this business are never listed: the legacy root
    // layout and another business.
    await firestore.collection('Users').doc('u1').collection('Orders').doc('stray')
      .set(checkoutOrder(createdDate: DateTime(2026, 10, 20)));
    await firestore.collection('Businesses/acme/Orders').doc('other-business')
      .set(checkoutOrder(createdDate: DateTime(2026, 10, 21), extra: {'userId': 'u1'}));
  });

  group('reading orders', () {
    test('getOrders lists customer orders newest first with the customer joined', () async {
      var orders = valueOf(await repository.getOrders());

      expect(orders.map((order) => order.orderId), [shippedId, deletedCustomerId, placedId, noProfileId]);

      var placed = orders[2];
      expect(placed.userId, 'u1');
      expect(placed.shippingFee, 99);
      expect(placed.codCharge, 0);
      expect(placed.grandTotal, 1497.0);
      expect(placed.code, 'AAAABBBB');
      expect(placed.stage, OrderStage.placed);
      expect(placed.hasStoredStatus, isFalse);
      expect(placed.createdAt, placedAt);
      expect(placed.customerName, 'Zoe Adams');
      expect(placed.customerEmail, 'zoe@example.com');
      expect(placed.recordedTotal, 1398.0);
      expect(placed.itemsSubtotal, 1398.0);
      expect(placed.totalMismatch, isFalse);
      expect(placed.itemCount, 1);
      expect(placed.unitCount, 2);
      expect(placed.shippingAddress, '12 MG Road, Pune 411001');
      expect(placed.products.single.productTitle, 'Classic T-Shirt');
      expect(placed.timeline.map((entry) => entry.done), [true, false, false, false]);
      expect(placed.cancelReason, isNull);

      var shipped = orders[0];
      expect(shipped.stage, OrderStage.shipped);
      expect(shipped.hasStoredStatus, isTrue);
      expect(shipped.code, 'CUSTOM01');
      expect(shipped.recordedTotal, 2499.0);
      expect(shipped.timeline[2].done, isTrue);

      // Deleted customer (tombstone) and missing profile.
      expect(orders[1].userId, 'u2');
      expect(orders[1].customerName, isNull);
      expect(orders[1].customerEmail, isNull);
      expect(orders[3].userId, 'u3');
      expect(orders[3].customerName, isNull);
      expect(orders[3].createdAt, isNull);
    });

    test('getUserOrders and getOrder read one customer', () async {
      var mine = valueOf(await repository.getUserOrders('u1'));
      expect(mine.map((order) => order.orderId), [shippedId, placedId]);
      expect(mine.every((order) => order.customerName == 'Zoe Adams'), isTrue);

      var orphan = valueOf(await repository.getUserOrders('u3'));
      expect(orphan.single.orderId, noProfileId);
      expect(orphan.single.customerName, isNull);

      var single = await loadOrder('u1', placedId);
      expect(single.orderId, placedId);
      expect(single.customerEmail, 'zoe@example.com');

      expect(errorOf(await repository.getOrder(userId: 'u1', orderId: 'missing')), 'This order no longer exists.');
      expect(errorOf(await repository.getOrder(userId: '', orderId: placedId)), 'This order no longer exists.');
    });
  });

  group('server price check', () {
    test('getOrder adds a check that matches the catalog', () async {
      await audits().doc(placedId).set(auditDoc('u1', placedId));

      var order = await loadOrder('u1', placedId);

      var audit = order.priceAudit!;
      expect(audit.matches, isTrue);
      expect(audit.expectedSubtotal, 1398.0);
      expect(audit.issues, isEmpty);
      expect(audit.checkedAt, checkedAt);
      // The rest of the order is read as before.
      expect(order.customerName, 'Zoe Adams');
      expect(order.recordedTotal, 1398.0);
    });

    test('getOrder reports the issues of a check that does not match', () async {
      await audits().doc(placedId).set(auditDoc('u1', placedId,
        matches: false,
        expectedSubtotal: 1998,
        issues: [
          {'type': 'product-archived', 'line': 0, 'productId': 'p1'},
          {'type': 'line-total-mismatch', 'line': 0, 'productId': 'p1', 'expected': 1998, 'recorded': 1398},
          {'type': 'subtotal-mismatch', 'expected': 1998, 'recorded': 1398},
        ],
      ));

      var audit = (await loadOrder('u1', placedId)).priceAudit!;

      expect(audit.matches, isFalse);
      expect(audit.expectedSubtotal, 1998.0);
      expect(audit.checkedAt, checkedAt);
      expect(audit.issues.map((issue) => issue.type), ['product-archived', 'line-total-mismatch', 'subtotal-mismatch']);
      var lineIssue = audit.issues[1];
      expect(lineIssue.line, 0);
      expect(lineIssue.productId, 'p1');
      expect(lineIssue.expected, 1998.0);
      expect(lineIssue.recorded, 1398.0);
      var orderIssue = audit.issues[2];
      expect(orderIssue.line, isNull);
      expect(orderIssue.productId, isNull);
      expect(orderIssue.expected, 1998.0);
      expect(orderIssue.recorded, 1398.0);
    });

    test('getOrder leaves the check out when there is none for this order', () async {
      // No OrderAudits document (the Cloud Functions are not deployed).
      expect((await loadOrder('u1', placedId)).priceAudit, isNull);

      // Without a boolean `matches` there is nothing reliable to report.
      await audits().doc(placedId).set({...auditDoc('u1', placedId), 'matches': 'yes'});
      expect((await loadOrder('u1', placedId)).priceAudit, isNull);

      // The check of another customer's order with the same id is never
      // used; this order has no fallback document.
      await audits().doc(placedId).set(otherOrdersCheck);
      expect((await loadOrder('u1', placedId)).priceAudit, isNull);
    });

    test('getOrder reads the fallback document when an order with the same id was checked first', () async {
      await audits().doc(placedId).set(otherOrdersCheck);
      await audits().doc('${placedId}_u1').set(auditDoc('u1', placedId,
        matches: false,
        expectedSubtotal: null,
        issues: [
          {'type': 'product-missing', 'line': 0, 'productId': 'p1'},
        ],
      ));

      var audit = (await loadOrder('u1', placedId)).priceAudit!;

      expect(audit.matches, isFalse);
      expect(audit.expectedSubtotal, isNull);
      expect(audit.issues.single.type, 'product-missing');
    });

    test('getOrder tolerates unexpected values in the check', () async {
      await audits().doc(placedId).set({
        'matches': true,
        'expectedSubtotal': 'a lot',
        'issues': 'none',
        'checkedAt': 'yesterday',
      });
      var audit = (await loadOrder('u1', placedId)).priceAudit!;
      expect(audit.matches, isTrue);
      expect(audit.expectedSubtotal, isNull);
      expect(audit.issues, isEmpty);
      expect(audit.checkedAt, isNull);

      await audits().doc(placedId).set({
        'orderPath': 'Businesses/babli/Orders/$placedId',
        'matches': true,
        'issues': [
          'not an issue',
          {'line': -1, 'expected': 'x', 'message': '  '},
        ],
      });
      audit = (await loadOrder('u1', placedId)).priceAudit!;
      // A check that lists issues is never reported as matching.
      expect(audit.matches, isFalse);
      var issue = audit.issues.single;
      expect(issue.type, 'unknown');
      expect(issue.line, isNull);
      expect(issue.expected, isNull);
      expect(issue.message, isNull);
    });

    test('a check that cannot be read fails neither the order read nor a status update', () async {
      var restricted = FakeFirebaseFirestore(securityRules: _auditsUnreadableRules);
      await restricted.doc('Businesses/babli/Orders/$placedId')
        .set(checkoutOrder(createdDate: placedAt, extra: {'userId': 'u1'}));
      await restricted.doc('Businesses/babli/OrderAudits/$placedId').set(auditDoc('u1', placedId));
      var restrictedRepository = AdminOrderRepositoryImpl(firestore: restricted, auth: signedInAdmin());

      var order = valueOf(await restrictedRepository.getOrder(userId: 'u1', orderId: placedId));
      expect(order.orderId, placedId);
      expect(order.recordedTotal, 1398.0);
      expect(order.priceAudit, isNull);

      var updated = valueOf(await restrictedRepository.updateStage(order, OrderStage.confirmed));
      expect(updated.stage, OrderStage.confirmed);
      expect(updated.priceAudit, isNull);
    });

    test('updateStage returns the order with its check, also for an order from a list', () async {
      await audits().doc(placedId).set(auditDoc('u1', placedId));
      var fromList = valueOf(await repository.getOrders()).firstWhere((order) => order.orderId == placedId);
      expect(fromList.priceAudit, isNull);

      var updated = valueOf(await repository.updateStage(fromList, OrderStage.confirmed));

      expect(updated.stage, OrderStage.confirmed);
      expect(updated.priceAudit?.matches, isTrue);
      expect(updated.priceAudit?.checkedAt, checkedAt);
    });

    test('getOrders and getUserOrders do not read the checks', () async {
      await audits().doc(placedId).set(auditDoc('u1', placedId));
      await audits().doc(shippedId).set(auditDoc('u1', shippedId,
        matches: false,
        issues: [
          {'type': 'subtotal-mismatch', 'expected': 2999, 'recorded': 2499},
        ],
      ));
      firestore.opened.clear();

      var all = valueOf(await repository.getOrders());
      var mine = valueOf(await repository.getUserOrders('u1'));

      expect(firestore.opened.where((path) => path.contains('OrderAudits')), isEmpty);
      expect(all, hasLength(4));
      expect(mine, hasLength(2));
      expect([...all, ...mine].every((order) => order.priceAudit == null), isTrue);

      // The single-order read does read it, so the recording sees such reads.
      await loadOrder('u1', placedId);
      expect(firestore.opened.where((path) => path.contains('OrderAudits')), isNotEmpty);
    });
  });

  group('updateStage', () {
    test('placed -> confirmed writes status, timeline, code and the admin stamp only', () async {
      var before = await orderData('u1', placedId);
      var order = await loadOrder('u1', placedId);

      var updated = valueOf(await repository.updateStage(order, OrderStage.confirmed));
      await settle();

      var after = await orderData('u1', placedId);
      var changed = {...before.keys, ...after.keys}.where((key) => '${before[key]}' != '${after[key]}').toSet();
      expect(changed, {'status', 'orderStatus', 'code', 'updatedAt', 'updatedBy'});
      expect(after['status'], 'confirmed');
      expect(after['code'], 'AAAABBBB');
      expect(after['updatedBy'], adminUid);
      expect(after['updatedAt'], isA<Timestamp>());
      expect(after.containsKey('cancelReason'), isFalse);

      var steps = stepsOf(after);
      expect(steps.map((entry) => entry['title']), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
      expect(steps.map((entry) => entry['done']), [true, true, false, false]);
      expect(steps.every((entry) => entry.keys.toSet().containsAll(['title', 'done', 'createdDate']) && entry.length == 3), isTrue);
      expect(steps.every((entry) => entry['createdDate'] is Timestamp), isTrue);
      expect((steps[0]['createdDate'] as Timestamp).toDate(), placedAt);

      expect(updated.stage, OrderStage.confirmed);
      expect(updated.hasStoredStatus, isTrue);
      expect(updated.code, 'AAAABBBB');
      expect(updated.customerName, 'Zoe Adams');
      expect(updated.timeline[1].done, isTrue);
      expect(updated.updatedAt, isNotNull);

      // The customer's My Orders still reads it.
      var customerView = OrderModel.fromMap({...after, 'orderId': placedId}).toEntity();
      expect(customerView.code, 'AAAABBBB');
      expect(customerView.orderStatus[1].done, isTrue);
    });

    test('keeps an existing code and the dates of steps already reached', () async {
      var order = await loadOrder('u1', shippedId);

      var updated = valueOf(await repository.updateStage(order, OrderStage.delivered));
      await settle();

      var after = await orderData('u1', shippedId);
      expect(after['status'], 'delivered');
      expect(after['code'], 'CUSTOM01');
      var steps = stepsOf(after);
      expect(steps.map((entry) => entry['done']), [true, true, true, true]);
      expect((steps[0]['createdDate'] as Timestamp).toDate(), shippedOrderAt);
      expect((steps[1]['createdDate'] as Timestamp).toDate(), DateTime(2026, 10, 11));
      expect((steps[2]['createdDate'] as Timestamp).toDate(), DateTime(2026, 10, 12));
      expect(updated.code, 'CUSTOM01');
      expect(updated.stage, OrderStage.delivered);
    });

    test('cancelling stores the reason and adds a Cancelled step', () async {
      var order = await loadOrder('u1', placedId);

      expect(
        errorOf(await repository.updateStage(order, OrderStage.cancelled)),
        'Enter a reason for cancelling the order.',
      );
      expect(
        errorOf(await repository.updateStage(order, OrderStage.cancelled, cancelReason: '   ')),
        'Enter a reason for cancelling the order.',
      );

      var updated = valueOf(await repository.updateStage(order, OrderStage.cancelled, cancelReason: '  Customer asked to cancel  '));
      await settle();

      var after = await orderData('u1', placedId);
      expect(after['status'], 'cancelled');
      expect(after['cancelReason'], 'Customer asked to cancel');
      expect(after['code'], 'AAAABBBB');
      var steps = stepsOf(after);
      expect(steps.map((entry) => entry['title']), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered', 'Cancelled']);
      expect(steps.map((entry) => entry['done']), [true, false, false, false, true]);
      expect(updated.stage, OrderStage.cancelled);
      expect(updated.cancelReason, 'Customer asked to cancel');
    });

    test('rejects skipped, backward and repeated transitions without writing', () async {
      var placed = await loadOrder('u1', placedId);
      var shipped = await loadOrder('u1', shippedId);
      var placedBefore = await orderData('u1', placedId);
      var shippedBefore = await orderData('u1', shippedId);

      expect(
        errorOf(await repository.updateStage(placed, OrderStage.shipped)),
        'Cannot change status from Placed to Shipped.',
      );
      expect(
        errorOf(await repository.updateStage(placed, OrderStage.placed)),
        'This order is already placed.',
      );
      expect(
        errorOf(await repository.updateStage(shipped, OrderStage.shipped)),
        'This order is already shipped.',
      );
      expect(
        errorOf(await repository.updateStage(shipped, OrderStage.confirmed)),
        'Cannot change status from Shipped to Confirmed.',
      );
      expect(
        errorOf(await repository.updateStage(shipped, OrderStage.cancelled, cancelReason: 'Too late')),
        'Cannot change status from Shipped to Cancelled.',
      );
      await settle();
      expect(await orderData('u1', placedId), placedBefore);
      expect(await orderData('u1', shippedId), shippedBefore);

      var delivered = valueOf(await repository.updateStage(shipped, OrderStage.delivered));
      await settle();
      expect(
        errorOf(await repository.updateStage(delivered, OrderStage.cancelled, cancelReason: 'Changed mind')),
        'Cannot change status from Delivered to Cancelled.',
      );
    });

    test('checks the stored status, not the possibly stale order on screen', () async {
      var stale = await loadOrder('u1', placedId);
      await orderRef('u1', placedId).update({'status': 'confirmed'});

      expect(errorOf(await repository.updateStage(stale, OrderStage.confirmed)), 'This order is already confirmed.');
      expect(
        errorOf(await repository.updateStage(stale, OrderStage.delivered)),
        'This order was changed to Confirmed in the meantime. Cannot change status from Confirmed to Delivered.',
      );

      var shipped = valueOf(await repository.updateStage(stale, OrderStage.shipped));
      expect(shipped.stage, OrderStage.shipped);
    });

    test('refuses hand-edited orders the rules would reject, with a clear message', () async {
      await putOrder('u1', 'legacy-status', checkoutOrder(createdDate: placedAt, extra: {'status': 'processing'}));
      await putOrder('u1', 'legacy-timeline', checkoutOrder(createdDate: placedAt, extra: {
        'orderStatus': [
          step('Order Placed', true, placedAt),
          step('Shipped', true, DateTime(2026, 10, 2)),
        ],
      }));

      var unknownStatus = await loadOrder('u1', 'legacy-status');
      expect(unknownStatus.hasStoredStatus, isFalse);
      expect(
        errorOf(await repository.updateStage(unknownStatus, OrderStage.confirmed)),
        'This order has an unknown status "processing". Correct it in the Firebase console first.',
      );

      var timelineOnly = await loadOrder('u1', 'legacy-timeline');
      expect(timelineOnly.stage, OrderStage.shipped);
      expect(
        errorOf(await repository.updateStage(timelineOnly, OrderStage.delivered)),
        "This order's timeline says Shipped but its status was never saved. Set its status field in the Firebase console first.",
      );
      await settle();
      expect((await orderData('u1', 'legacy-status'))['status'], 'processing');
      expect((await orderData('u1', 'legacy-timeline')).containsKey('status'), isFalse);
    });

    test('fails cleanly for a missing order or a signed-out session', () async {
      var order = await loadOrder('u1', placedId);
      var signedOutRepository = AdminOrderRepositoryImpl(firestore: firestore, auth: signedOut());
      expect(
        errorOf(await signedOutRepository.updateStage(order, OrderStage.confirmed)),
        AdminErrorMessages.sessionExpired,
      );

      await orderRef('u1', placedId).delete();
      expect(errorOf(await repository.updateStage(order, OrderStage.confirmed)), 'This order no longer exists.');
    });
  });
}
