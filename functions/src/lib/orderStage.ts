/**
 * Order stage helpers. They mirror OrderStage and OrderStageFlow in
 * lib/domain/order/ (Flutter) and the order rules in firestore.rules; keep
 * the three in sync.
 */

export const ORDER_STAGES = ['placed', 'confirmed', 'shipped', 'delivered', 'cancelled'] as const;

export type OrderStage = (typeof ORDER_STAGES)[number];

/** Fulfilment steps in order (OrderStageFlow.steps). 'cancelled' is a terminal branch. */
export const FULFILMENT_STEPS: readonly OrderStage[] = ['placed', 'confirmed', 'shipped', 'delivered'];

/** Titles of the customer-visible `orderStatus` timeline (OrderStage.title). */
export const STAGE_TITLES: Readonly<Record<OrderStage, string>> = {
  placed: 'Order Placed',
  confirmed: 'Order Confirmed',
  shipped: 'Shipped',
  delivered: 'Delivered',
  cancelled: 'Cancelled',
};

/** One `orderStatus` timeline entry. T is the timestamp type (Firestore Timestamp in production). */
export interface TimelineStep<T> {
  title: string;
  done: boolean;
  createdDate: T;
}

/** OrderStage.tryParse: the stage named by a stored `status`, or null. */
export function parseStage(value: unknown): OrderStage | null {
  return typeof value === 'string' && (ORDER_STAGES as readonly string[]).includes(value)
    ? (value as OrderStage)
    : null;
}

/**
 * OrderStageFlow.initialTimeline: "Order Placed" done, the later fulfilment
 * steps pending, every step dated [createdAt]. Firestore does not accept
 * serverTimestamp() inside arrays, so pass a concrete timestamp.
 */
export function initialTimeline<T>(createdAt: T): TimelineStep<T>[] {
  return FULFILMENT_STEPS.map((stage) => ({
    title: STAGE_TITLES[stage],
    done: stage === 'placed',
    createdDate: createdAt,
  }));
}

/** OrderStageFlow.stageForTitle: maps a timeline title such as "Order Confirmed" to its stage. */
export function stageForTitle(title: string): OrderStage | null {
  const lower = title.toLowerCase();
  if (lower.includes('cancel')) return 'cancelled';
  if (lower.includes('deliver')) return 'delivered';
  if (lower.includes('ship')) return 'shipped';
  if (lower.includes('confirm') || lower.includes('process')) return 'confirmed';
  if (lower.includes('place')) return 'placed';
  return null;
}

/**
 * OrderStageFlow.resolve: the `status` field when it names a stage, otherwise
 * the last completed timeline step, otherwise 'placed'. Timeline entries are
 * read as tolerantly as OrderStatusModel.fromMap does.
 */
export function resolveStage(status: unknown, timeline: unknown): OrderStage {
  const parsed = parseStage(status);
  if (parsed) return parsed;

  let latest: OrderStage | null = null;
  for (const entry of Array.isArray(timeline) ? timeline : []) {
    if (typeof entry !== 'object' || entry === null) continue;
    const step = entry as { title?: unknown; done?: unknown };
    if (step.done !== true) continue;
    const stage = stageForTitle(step.title == null ? '' : String(step.title));
    if (!stage) continue;
    if (stage === 'cancelled') return 'cancelled';
    if (latest === null || FULFILMENT_STEPS.indexOf(stage) > FULFILMENT_STEPS.indexOf(latest)) {
      latest = stage;
    }
  }
  return latest ?? 'placed';
}

/**
 * OrderStageFlow.codeFromOrderId: the first 8 characters of the order
 * document id, upper-cased (the whole id when it is shorter); 'N/A' for no id.
 * firestore.rules (expectedOrderCode) accepts exactly this value.
 */
export function codeFromOrderId(orderId: string | null | undefined): string {
  if (orderId == null || orderId.length === 0) return 'N/A';
  return orderId.substring(0, Math.min(orderId.length, 8)).toUpperCase();
}
