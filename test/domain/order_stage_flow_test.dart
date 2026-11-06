import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/entities/order_status.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Timestamp at(int day, [int hour = 0]) => Timestamp.fromDate(DateTime(2026, 10, day, hour));

  OrderStatusEntity entry(String title, bool done, Timestamp date) {
    return OrderStatusEntity(title: title, done: done, createdDate: date);
  }

  group('transitions', () {
    test('allowedNext follows placed -> confirmed -> shipped -> delivered, cancel before shipping', () {
      expect(OrderStageFlow.allowedNext(OrderStage.placed), [OrderStage.confirmed, OrderStage.cancelled]);
      expect(OrderStageFlow.allowedNext(OrderStage.confirmed), [OrderStage.shipped, OrderStage.cancelled]);
      expect(OrderStageFlow.allowedNext(OrderStage.shipped), [OrderStage.delivered]);
      expect(OrderStageFlow.allowedNext(OrderStage.delivered), isEmpty);
      expect(OrderStageFlow.allowedNext(OrderStage.cancelled), isEmpty);
    });

    test('canTransition refuses skipping, going backwards and leaving a final stage', () {
      expect(OrderStageFlow.canTransition(OrderStage.placed, OrderStage.confirmed), isTrue);
      expect(OrderStageFlow.canTransition(OrderStage.confirmed, OrderStage.cancelled), isTrue);
      expect(OrderStageFlow.canTransition(OrderStage.shipped, OrderStage.delivered), isTrue);

      expect(OrderStageFlow.canTransition(OrderStage.placed, OrderStage.shipped), isFalse);
      expect(OrderStageFlow.canTransition(OrderStage.placed, OrderStage.delivered), isFalse);
      expect(OrderStageFlow.canTransition(OrderStage.confirmed, OrderStage.placed), isFalse);
      expect(OrderStageFlow.canTransition(OrderStage.shipped, OrderStage.cancelled), isFalse);
      expect(OrderStageFlow.canTransition(OrderStage.delivered, OrderStage.cancelled), isFalse);
      expect(OrderStageFlow.canTransition(OrderStage.cancelled, OrderStage.placed), isFalse);
      for (var stage in OrderStage.values) {
        expect(OrderStageFlow.canTransition(stage, stage), isFalse, reason: stage.name);
      }
    });
  });

  group('resolve', () {
    test('a stored status wins over the timeline', () {
      var timeline = [entry('Order Placed', true, at(1)), entry('Delivered', true, at(5))];
      expect(OrderStageFlow.resolve(status: 'shipped', timeline: timeline), OrderStage.shipped);
    });

    test('without a status, the furthest completed step counts', () {
      expect(OrderStageFlow.resolve(timeline: [
        entry('Order Placed', true, at(1)),
        entry('Order Confirmed', true, at(2)),
        entry('Shipped', false, at(1)),
        entry('Delivered', false, at(1)),
      ]), OrderStage.confirmed);

      // Out-of-order entries and unknown or unfinished titles.
      expect(OrderStageFlow.resolve(timeline: [
        entry('Shipped', true, at(3)),
        entry('Order Placed', true, at(1)),
        entry('Gift wrapped', true, at(2)),
        entry('Delivered', false, at(1)),
      ]), OrderStage.shipped);
    });

    test('understands legacy titles and cancellations', () {
      expect(OrderStageFlow.resolve(timeline: [entry('Processing', true, at(2))]), OrderStage.confirmed);
      expect(OrderStageFlow.resolve(timeline: [entry('Order Shipped', true, at(3))]), OrderStage.shipped);
      expect(OrderStageFlow.resolve(timeline: [entry('order delivered', true, at(4))]), OrderStage.delivered);
      expect(OrderStageFlow.resolve(timeline: [
        entry('Order Placed', true, at(1)),
        entry('Order Confirmed', true, at(2)),
        entry('Order Cancelled', true, at(3)),
      ]), OrderStage.cancelled);
      expect(OrderStageFlow.stageForTitle('Something else'), isNull);
    });

    test('falls back to placed', () {
      expect(OrderStageFlow.resolve(), OrderStage.placed);
      expect(OrderStageFlow.resolve(status: 'bogus'), OrderStage.placed);
      expect(OrderStageFlow.resolve(status: 42, timeline: const []), OrderStage.placed);
      expect(OrderStageFlow.resolve(timeline: [entry('Shipped', false, at(1))]), OrderStage.placed);
      expect(OrderStage.tryParse('delivered'), OrderStage.delivered);
      expect(OrderStage.tryParse('Delivered'), isNull);
    });
  });

  group('timelines', () {
    test('initialTimeline has the four steps with only "Order Placed" done', () {
      var created = at(1, 9);
      var timeline = OrderStageFlow.initialTimeline(created);

      expect(timeline.map((e) => e.title), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
      expect(timeline.map((e) => e.done), [true, false, false, false]);
      expect(timeline.every((e) => e.createdDate == created), isTrue);
    });

    test('timelineFor keeps the dates of reached steps and dates new ones now', () {
      var created = at(1, 9);
      var confirmed = OrderStageFlow.timelineFor(
        OrderStage.confirmed,
        current: OrderStageFlow.initialTimeline(created),
        now: at(2),
        createdAt: created,
      );
      expect(confirmed.map((e) => e.done), [true, true, false, false]);
      expect(confirmed.map((e) => e.createdDate), [created, at(2), created, created]);

      var shipped = OrderStageFlow.timelineFor(OrderStage.shipped, current: confirmed, now: at(3), createdAt: created);
      expect(shipped.map((e) => e.done), [true, true, true, false]);
      expect(shipped.map((e) => e.createdDate), [created, at(2), at(3), created]);

      var delivered = OrderStageFlow.timelineFor(OrderStage.delivered, current: shipped, now: at(4), createdAt: created);
      expect(delivered.map((e) => e.done), [true, true, true, true]);
      expect(delivered.map((e) => e.createdDate), [created, at(2), at(3), at(4)]);
    });

    test('an empty timeline starts from the order date', () {
      var created = at(1, 9);
      var confirmed = OrderStageFlow.timelineFor(OrderStage.confirmed, current: const [], now: at(2), createdAt: created);
      expect(confirmed.first.createdDate, created);
      expect(confirmed.first.done, isTrue);
    });

    test('cancelling keeps reached steps and appends a completed "Cancelled" step', () {
      var created = at(1, 9);
      var confirmed = OrderStageFlow.timelineFor(
        OrderStage.confirmed,
        current: OrderStageFlow.initialTimeline(created),
        now: at(2),
        createdAt: created,
      );

      var cancelled = OrderStageFlow.timelineFor(OrderStage.cancelled, current: confirmed, now: at(3), createdAt: created);

      expect(cancelled.map((e) => e.title), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered', 'Cancelled']);
      expect(cancelled.map((e) => e.done), [true, true, false, false, true]);
      expect(cancelled.map((e) => e.createdDate), [created, at(2), created, created, at(3)]);
      expect(OrderStageFlow.resolve(timeline: cancelled), OrderStage.cancelled);
    });
  });

  group('helpers', () {
    test('codeFromOrderId', () {
      expect(OrderStageFlow.codeFromOrderId('abcdefghijkl'), 'ABCDEFGH');
      expect(OrderStageFlow.codeFromOrderId('abc'), 'ABC');
      expect(OrderStageFlow.codeFromOrderId(''), 'N/A');
      expect(OrderStageFlow.codeFromOrderId(null), 'N/A');
    });

    test('parseCreatedDate reads DateTime.toString() and rejects anything else', () {
      var placed = DateTime(2026, 10, 20, 14, 5, 33, 120);
      expect(OrderStageFlow.parseCreatedDate(placed.toString()), placed);
      expect(OrderStageFlow.parseCreatedDate(''), isNull);
      expect(OrderStageFlow.parseCreatedDate(null), isNull);
      expect(OrderStageFlow.parseCreatedDate('yesterday'), isNull);
    });

    test('stage labels and open/terminal flags', () {
      expect(OrderStage.values.where((stage) => stage.isOpen), [OrderStage.placed, OrderStage.confirmed, OrderStage.shipped]);
      expect(OrderStage.values.where((stage) => stage.isTerminal), [OrderStage.delivered, OrderStage.cancelled]);
      expect(OrderStage.confirmed.title, 'Order Confirmed');
      expect(OrderStage.confirmed.label, 'Confirmed');
      expect(OrderStage.cancelled.value, 'cancelled');
    });
  });
}
