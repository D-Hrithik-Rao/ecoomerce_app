import * as logger from 'firebase-functions/logger';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { FieldValue, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { COLLECTIONS, TRIGGER_OPTIONS } from '../config';
import { db } from '../firebase';
import { errorMessage } from '../lib/errors';
import { buildOrderStamp } from '../lib/orderStamp';
import { checkOrderPricing, type ProductLookup } from '../lib/pricing';

export interface NewOrder {
  userId: string;
  orderId: string;
  /** The order document as the customer created it. */
  data: Record<string, unknown>;
}

/**
 * Adds the backend fields the customer cannot write (code, status, initial
 * orderStatus timeline, userId, createdAt) in a transaction that only fills
 * fields that are still absent, so an admin update that got there first is
 * never overwritten.
 */
export async function stampNewOrder(firestore: Firestore, order: NewOrder): Promise<string[]> {
  const orderRef = firestore.collection(COLLECTIONS.users).doc(order.userId)
    .collection(COLLECTIONS.orders).doc(order.orderId);
  return firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(orderRef);
    if (!snapshot.exists) return [];
    const updates = buildOrderStamp(snapshot.data() ?? {}, {
      orderId: order.orderId,
      userId: order.userId,
      now: Timestamp.now(),
      serverTimestamp: FieldValue.serverTimestamp(),
    });
    const fields = Object.keys(updates);
    if (fields.length > 0) tx.update(orderRef, updates);
    return fields;
  });
}

/**
 * Compares the order with the catalog and stores the result in
 * OrderAudits/{orderId} (admin-readable only), never on the customer's order.
 * If that id already holds the audit of a different order path (another
 * customer's order with the same id), this one is written to
 * OrderAudits/{orderId}_{userId} instead of overwriting it.
 */
export async function auditNewOrder(firestore: Firestore, order: NewOrder): Promise<{ auditId: string; matches: boolean }> {
  const orderPath = `${COLLECTIONS.users}/${order.userId}/${COLLECTIONS.orders}/${order.orderId}`;
  const products = firestore.collection(COLLECTIONS.products);
  const lookup: ProductLookup = async (productId) => {
    const snapshot = await products.doc(productId).get();
    if (!snapshot.exists) return null;
    const product = snapshot.data() ?? {};
    return { price: product.price, discountedPrice: product.discountedPrice, archived: product.archived };
  };

  const result = await checkOrderPricing(order.data, lookup);
  const audit = {
    userId: order.userId,
    orderId: order.orderId,
    orderPath,
    recordedTotal: result.recordedTotal,
    expectedSubtotal: result.expectedSubtotal,
    matches: result.matches,
    issues: result.issues,
    lineCount: result.lineCount,
    checkedAt: FieldValue.serverTimestamp(),
  };

  const audits = firestore.collection(COLLECTIONS.orderAudits);
  const auditId = await firestore.runTransaction(async (tx) => {
    const primary = audits.doc(order.orderId);
    const existing = await tx.get(primary);
    const target = existing.exists && existing.get('orderPath') !== orderPath
      ? audits.doc(`${order.orderId}_${order.userId}`)
      : primary;
    tx.set(target, audit);
    return target.id;
  });

  if (!result.matches) {
    logger.warn('Order price check found issues', {
      orderPath,
      auditId,
      issues: result.issues.length,
      types: [...new Set(result.issues.map((entry) => entry.type))],
    });
  }
  return { auditId, matches: result.matches };
}

/** Stamps, then audits a new order. Each step's failure is logged without skipping the other. */
export async function processNewOrder(firestore: Firestore, order: NewOrder): Promise<void> {
  const failed: string[] = [];
  try {
    await stampNewOrder(firestore, order);
  } catch (error) {
    failed.push('stamp');
    logger.error('onOrderCreated: could not stamp the order', { userId: order.userId, orderId: order.orderId, error: errorMessage(error) });
  }
  try {
    await auditNewOrder(firestore, order);
  } catch (error) {
    failed.push('audit');
    logger.error('onOrderCreated: could not write the price check', { userId: order.userId, orderId: order.orderId, error: errorMessage(error) });
  }
  if (failed.length > 0) {
    // Retries are off, so this only marks the execution as failed in the logs.
    throw new Error(`onOrderCreated could not ${failed.join(' and ')} Users/${order.userId}/Orders/${order.orderId}`);
  }
}

/**
 * Runs once for every new Users/{userId}/Orders/{orderId} document.
 * Retries are disabled: a failed run is logged and not repeated.
 */
export const onOrderCreated = onDocumentCreated(
  { ...TRIGGER_OPTIONS, document: 'Users/{userId}/Orders/{orderId}' },
  async (event) => {
    const data = event.data?.data();
    if (!data) {
      logger.warn('onOrderCreated: event without document data', { document: event.document });
      return;
    }
    await processNewOrder(db(), { userId: event.params.userId, orderId: event.params.orderId, data });
  },
);
