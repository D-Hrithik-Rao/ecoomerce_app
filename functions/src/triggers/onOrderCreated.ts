import * as logger from 'firebase-functions/logger';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { FieldValue, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { TRIGGER_OPTIONS } from '../config';
import { db } from '../firebase';
import { errorMessage } from '../lib/errors';
import { buildOrderStamp } from '../lib/orderStamp';
import { businessPaths, ORDER_TRIGGER_DOCUMENT } from '../lib/paths';
import { checkOrderPricing, type ProductLookup } from '../lib/pricing';

export interface NewOrder {
  /** The {businessId} path parameter. */
  businessId: string;
  orderId: string;
  /** The order document as the shopper created it. */
  data: Record<string, unknown>;
}

/** The order's owner as checkout wrote it (`userId`), or null. */
function ownerOf(order: NewOrder): string | null {
  return typeof order.data.userId === 'string' && order.data.userId.length > 0 ? order.data.userId : null;
}

/**
 * Fills backend fields that are still absent (code, status, initial
 * orderStatus timeline, businessId, createdAt) in a transaction, so an admin
 * update that got there first is never overwritten. v1 checkout already
 * writes all of them, so for those orders nothing is written (idempotent).
 * Resolves the names of the fields written.
 */
export async function stampNewOrder(firestore: Firestore, order: NewOrder): Promise<string[]> {
  const orderRef = firestore.doc(businessPaths(order.businessId).order(order.orderId));
  return firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(orderRef);
    if (!snapshot.exists) return [];
    const updates = buildOrderStamp(snapshot.data() ?? {}, {
      orderId: order.orderId,
      businessId: order.businessId,
      now: Timestamp.now(),
      serverTimestamp: FieldValue.serverTimestamp(),
    });
    const fields = Object.keys(updates);
    if (fields.length > 0) tx.update(orderRef, updates);
    return fields;
  });
}

/**
 * Compares the order with the business's catalog
 * (Businesses/{bid}/Products) and stores the result in
 * Businesses/{bid}/OrderAudits/{orderId} (admin-readable only), never on the
 * shopper's order. Order ids are unique within the business's Orders
 * collection, so the audit id is the order id; a re-run replaces it.
 */
export async function auditNewOrder(firestore: Firestore, order: NewOrder): Promise<{ auditId: string; matches: boolean }> {
  const paths = businessPaths(order.businessId);
  const orderPath = paths.order(order.orderId);
  const lookup: ProductLookup = async (productId) => {
    const snapshot = await firestore.doc(paths.product(productId)).get();
    if (!snapshot.exists) return null;
    const product = snapshot.data() ?? {};
    return { price: product.price, discountedPrice: product.discountedPrice, archived: product.archived };
  };

  const result = await checkOrderPricing(order.data, lookup);
  const audit = {
    businessId: order.businessId,
    userId: ownerOf(order),
    orderId: order.orderId,
    orderPath,
    recordedTotal: result.recordedTotal,
    expectedSubtotal: result.expectedSubtotal,
    matches: result.matches,
    issues: result.issues,
    lineCount: result.lineCount,
    checkedAt: FieldValue.serverTimestamp(),
  };

  const auditRef = firestore.doc(paths.orderAudit(order.orderId));
  await auditRef.set(audit);

  if (!result.matches) {
    logger.warn('Order price check found issues', {
      orderPath,
      auditId: auditRef.id,
      issues: result.issues.length,
      types: [...new Set(result.issues.map((entry) => entry.type))],
    });
  }
  return { auditId: auditRef.id, matches: result.matches };
}

/** Stamps, then audits a new order. Each step's failure is logged without skipping the other. */
export async function processNewOrder(firestore: Firestore, order: NewOrder): Promise<void> {
  const failed: string[] = [];
  const context = { businessId: order.businessId, orderId: order.orderId };
  try {
    await stampNewOrder(firestore, order);
  } catch (error) {
    failed.push('stamp');
    logger.error('onOrderCreated: could not stamp the order', { ...context, error: errorMessage(error) });
  }
  try {
    await auditNewOrder(firestore, order);
  } catch (error) {
    failed.push('audit');
    logger.error('onOrderCreated: could not write the price check', { ...context, error: errorMessage(error) });
  }
  if (failed.length > 0) {
    // Retries are off, so this only marks the execution as failed in the logs.
    throw new Error(`onOrderCreated could not ${failed.join(' and ')} ${businessPaths(order.businessId).order(order.orderId)}`);
  }
}

/**
 * Runs once for every new Businesses/{businessId}/Orders/{orderId} document.
 * Retries are disabled: a failed run is logged and not repeated.
 */
export const onOrderCreated = onDocumentCreated(
  { ...TRIGGER_OPTIONS, document: ORDER_TRIGGER_DOCUMENT },
  async (event) => {
    const data = event.data?.data();
    if (!data) {
      logger.warn('onOrderCreated: event without document data', { document: event.document });
      return;
    }
    await processNewOrder(db(), { businessId: event.params.businessId, orderId: event.params.orderId, data });
  },
);
