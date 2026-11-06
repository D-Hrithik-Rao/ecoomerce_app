import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import {
  codeFromOrderId,
  initialTimeline,
  parseStage,
  resolveStage,
  stageForTitle,
  STAGE_TITLES,
} from '../../src/lib/orderStage';
import { buildOrderStamp } from '../../src/lib/orderStamp';

describe('codeFromOrderId (OrderStageFlow.codeFromOrderId)', () => {
  it('upper-cases the first 8 characters', () => {
    assert.equal(codeFromOrderId('a1b2c3d4e5f6g7h8i9j0'), 'A1B2C3D4');
    assert.equal(codeFromOrderId('AbCdEfGh'), 'ABCDEFGH');
  });

  it('uses the whole id when it is shorter than 8 characters', () => {
    assert.equal(codeFromOrderId('ab1'), 'AB1');
    assert.equal(codeFromOrderId('x'), 'X');
  });

  it("returns 'N/A' without an id", () => {
    assert.equal(codeFromOrderId(''), 'N/A');
    assert.equal(codeFromOrderId(null), 'N/A');
    assert.equal(codeFromOrderId(undefined), 'N/A');
  });
});

describe('initialTimeline (OrderStageFlow.initialTimeline)', () => {
  it('has the four fulfilment steps, only "Order Placed" done, all with the same date', () => {
    const at = { seconds: 1, nanoseconds: 0 };
    const timeline = initialTimeline(at);
    assert.deepEqual(timeline.map((step) => step.title), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
    assert.deepEqual(timeline.map((step) => step.done), [true, false, false, false]);
    for (const step of timeline) {
      assert.equal(step.createdDate, at);
      assert.deepEqual(Object.keys(step).sort(), ['createdDate', 'done', 'title']);
    }
  });

  it('uses the same titles as the app', () => {
    assert.deepEqual(STAGE_TITLES, {
      placed: 'Order Placed',
      confirmed: 'Order Confirmed',
      shipped: 'Shipped',
      delivered: 'Delivered',
      cancelled: 'Cancelled',
    });
  });
});

describe('stageForTitle / parseStage / resolveStage (OrderStageFlow.resolve)', () => {
  it('maps timeline titles like the app', () => {
    assert.equal(stageForTitle('Order Cancelled'), 'cancelled');
    assert.equal(stageForTitle('Delivered'), 'delivered');
    assert.equal(stageForTitle('Shipped'), 'shipped');
    assert.equal(stageForTitle('Order Confirmed'), 'confirmed');
    assert.equal(stageForTitle('Processing'), 'confirmed');
    assert.equal(stageForTitle('Order Placed'), 'placed');
    assert.equal(stageForTitle('Something else'), null);
  });

  it('parses stored statuses strictly', () => {
    assert.equal(parseStage('shipped'), 'shipped');
    assert.equal(parseStage('Shipped'), null);
    assert.equal(parseStage(3), null);
  });

  it('prefers the stored status, then the last completed step, then placed', () => {
    const timeline = [
      { title: 'Order Placed', done: true },
      { title: 'Order Confirmed', done: true },
      { title: 'Shipped', done: false },
    ];
    assert.equal(resolveStage('delivered', timeline), 'delivered');
    assert.equal(resolveStage(undefined, timeline), 'confirmed');
    assert.equal(resolveStage('bogus', timeline), 'confirmed');
    assert.equal(resolveStage(undefined, [{ title: 'Order Placed', done: true }, { title: 'Cancelled', done: true }]), 'cancelled');
    assert.equal(resolveStage(undefined, undefined), 'placed');
    assert.equal(resolveStage(null, 'not a list'), 'placed');
    assert.equal(resolveStage(undefined, [null, 7, { title: 'Shipped', done: 'yes' }]), 'placed');
  });
});

describe('buildOrderStamp (onOrderCreated, only absent fields)', () => {
  const ctx = { orderId: 'abcdefghij1234567890', businessId: 'babli', now: 'NOW', serverTimestamp: 'SERVER_TS' };

  it('stamps every backend field on a fresh checkout order', () => {
    const order = { products: [{}], createdDate: '2026-10-20 10:00:00.000', itemCount: 1, totalPrice: 10, shippingAddress: '' };
    const updates = buildOrderStamp(order, ctx);
    assert.deepEqual(Object.keys(updates).sort(), ['businessId', 'code', 'createdAt', 'orderStatus', 'status']);
    assert.equal(updates.code, 'ABCDEFGH');
    assert.equal(updates.status, 'placed');
    assert.equal(updates.businessId, 'babli');
    assert.equal(updates.createdAt, 'SERVER_TS');
    assert.deepEqual(updates.orderStatus, initialTimeline('NOW'));
    assert.equal('userId' in updates, false, 'the owner is never invented');
  });

  it('never overwrites what an admin already wrote', () => {
    const order = {
      status: 'confirmed',
      orderStatus: [{ title: 'Order Placed', done: true, createdDate: 'T1' }, { title: 'Order Confirmed', done: true, createdDate: 'T2' }],
      code: 'KEEPME12',
      businessId: 'babli',
      createdAt: 'T0',
    };
    assert.deepEqual(buildOrderStamp(order, ctx), {});
  });

  it('is a no-op for a v1 order that checkout already stamped (14 keys), and stamping twice changes nothing', () => {
    const clientOrder = {
      products: [{}], createdDate: '2026-11-06 10:00:00.000', itemCount: 1, totalPrice: 10, shippingAddress: '',
      userId: 'cust1', businessId: 'babli', paymentMethod: 'cod', shippingFee: 99, codCharge: 0,
      code: 'ABCDEFGH', status: 'placed', orderStatus: initialTimeline('DEVICE_TS'), createdAt: 'REQUEST_TIME',
    };
    assert.deepEqual(buildOrderStamp(clientOrder, ctx), {});
    const legacy = { products: [{}], totalPrice: 10 };
    const stamped = { ...legacy, ...buildOrderStamp(legacy, ctx) };
    assert.deepEqual(buildOrderStamp(stamped, ctx), {});
  });

  it('derives a missing status from the timeline and leaves the timeline alone', () => {
    const order = { orderStatus: [{ title: 'Order Placed', done: true }, { title: 'Shipped', done: true }] };
    const updates = buildOrderStamp(order, ctx);
    assert.equal(updates.status, 'shipped');
    assert.equal('orderStatus' in updates, false);
  });

  it('does not invent a timeline for an order that is already past placed', () => {
    const updates = buildOrderStamp({ status: 'confirmed' }, ctx);
    assert.equal('orderStatus' in updates, false);
    assert.equal('status' in updates, false);
  });

  it('treats null and empty values as absent, like the app and the rules', () => {
    const updates = buildOrderStamp({ code: '', status: null, orderStatus: [], businessId: null, createdAt: null }, ctx);
    assert.equal(updates.code, 'ABCDEFGH');
    assert.equal(updates.status, 'placed');
    assert.deepEqual(updates.orderStatus, initialTimeline('NOW'));
    assert.equal(updates.businessId, 'babli');
    assert.equal(updates.createdAt, 'SERVER_TS');
    assert.equal(buildOrderStamp({ code: 12345678 }, ctx).code, 'ABCDEFGH');
  });

  it('keeps an unknown non-empty status for an admin to correct', () => {
    const updates = buildOrderStamp({ status: 'on-hold' }, ctx);
    assert.equal('status' in updates, false);
    assert.equal('orderStatus' in updates, false);
  });

  it('stamps short order ids with the whole id', () => {
    assert.equal(buildOrderStamp({}, { ...ctx, orderId: 'ab1' }).code, 'AB1');
  });
});
