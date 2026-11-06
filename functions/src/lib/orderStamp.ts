import { codeFromOrderId, initialTimeline, resolveStage } from './orderStage';

export interface OrderStampContext<T, S> {
  /** Order document id (the {orderId} path parameter). */
  orderId: string;
  /** Business id (the {businessId} path parameter). */
  businessId: string;
  /** Concrete timestamp for the timeline entries (serverTimestamp is not allowed in arrays). */
  now: T;
  /** Sentinel written as `createdAt` (FieldValue.serverTimestamp() in production). */
  serverTimestamp: S;
}

const isMissing = (value: unknown): boolean => value === undefined || value === null;

/**
 * Fields onOrderCreated adds to a new order. Only ABSENT fields are returned,
 * so whatever the shopper's checkout or an admin already wrote is never
 * overwritten. In v1 checkout writes code, status, orderStatus, userId,
 * businessId and createdAt itself (firestore.rules validNewOrder), so for
 * such an order the result is empty and the stamp is a no-op; running it
 * twice changes nothing:
 * - code: when there is no non-empty code string (same test as the app and
 *   firestore.rules), set to codeFromOrderId(orderId).
 * - status: when missing, the stage the app would show (the last completed
 *   timeline step, otherwise 'placed').
 * - orderStatus: when missing or empty AND the order is still 'placed', the
 *   initial timeline. A timeline is never invented for a later status.
 * - businessId (the path's business) and createdAt: when missing. userId is
 *   never invented (the path no longer carries the owner).
 */
export function buildOrderStamp<T, S>(
  data: Record<string, unknown>,
  ctx: OrderStampContext<T, S>,
): Record<string, unknown> {
  const updates: Record<string, unknown> = {};

  if (typeof data.code !== 'string' || data.code.length === 0) {
    updates.code = codeFromOrderId(ctx.orderId);
  }

  const statusMissing = isMissing(data.status);
  const status = statusMissing ? resolveStage(undefined, data.orderStatus) : data.status;
  if (statusMissing) updates.status = status;

  const timelineMissing =
    isMissing(data.orderStatus) || (Array.isArray(data.orderStatus) && data.orderStatus.length === 0);
  if (timelineMissing && status === 'placed') {
    updates.orderStatus = initialTimeline(ctx.now);
  }

  if (isMissing(data.businessId)) updates.businessId = ctx.businessId;
  if (isMissing(data.createdAt)) updates.createdAt = ctx.serverTimestamp;

  return updates;
}
