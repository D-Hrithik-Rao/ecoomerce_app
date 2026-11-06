import { finiteNumber, isPlainObject, isValidProductId } from './validation';

/**
 * Price check of a new order against the catalog.
 *
 * Checkout writes, per line, `productPrice` (the LIST price) and
 * `totalPrice` = current price x quantity, where the current price is
 * `discountedPrice` when it is not 0, otherwise `price`
 * (ProductPriceHelper.provideCurrentPrice). The order's `totalPrice` is the
 * items subtotal (shipping is not stored). So each line is compared as
 * expected = currentPrice(product) x productQuantity  vs  line.totalPrice,
 * and the sum of the expected lines vs the order totalPrice. productPrice x
 * quantity is deliberately NOT compared: it ignores discounts.
 */

export type PricingIssueType =
  | 'invalid-order-total'
  | 'invalid-products'
  | 'item-count-mismatch'
  | 'invalid-line'
  | 'invalid-product-id'
  | 'invalid-quantity'
  | 'invalid-line-total'
  | 'product-missing'
  | 'product-archived'
  | 'invalid-product-price'
  | 'line-total-mismatch'
  | 'lookup-failed'
  | 'line-check-failed'
  | 'subtotal-mismatch';

/** One finding. Optional fields are omitted (never undefined) so it can be stored in Firestore. */
export interface PricingIssue {
  type: PricingIssueType;
  /** Index of the line in `products`. */
  line?: number;
  productId?: string;
  expected?: number;
  recorded?: number;
  message?: string;
}

/** The catalog fields the check reads from Products/{productId}. */
export interface ProductPriceInfo {
  price?: unknown;
  discountedPrice?: unknown;
  archived?: unknown;
}

/** Reads a product; resolves null when Products/{productId} does not exist. */
export type ProductLookup = (productId: string) => Promise<ProductPriceInfo | null>;

export interface PricingResult {
  /** The order's totalPrice, or null when it is not a number. */
  recordedTotal: number | null;
  /** Sum of the expected line totals; null when some line could not be priced. */
  expectedSubtotal: number | null;
  /** True only when every line was priced and matched and nothing else was found. */
  matches: boolean;
  issues: PricingIssue[];
  lineCount: number;
}

/** Amounts are equal when they differ by less than half a cent (absorbs float noise). */
export function amountsMatch(a: number, b: number): boolean {
  return Math.abs(a - b) < 0.005;
}

/** Rounds to cents for storage and display. */
export function roundMoney(value: number): number {
  return Math.round(value * 100) / 100;
}

/**
 * The price a customer pays per unit: discountedPrice when it is set and not
 * 0, otherwise price. A missing discountedPrice counts as 0 (no discount).
 * Null when the product's price fields are not numbers.
 */
export function expectedUnitPrice(product: ProductPriceInfo): number | null {
  const price = finiteNumber(product.price);
  if (price === null) return null;
  if (product.discountedPrice === undefined || product.discountedPrice === null) return price;
  const discounted = finiteNumber(product.discountedPrice);
  if (discounted === null) return null;
  return discounted !== 0 ? discounted : price;
}

function issue(fields: PricingIssue): PricingIssue {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(fields)) {
    if (value !== undefined) clean[key] = value;
  }
  return clean as unknown as PricingIssue;
}

function errorText(error: unknown): string {
  const text = error instanceof Error ? error.message : String(error);
  return text.length > 300 ? `${text.slice(0, 297)}...` : text;
}

/** A display-safe copy of a product id taken from customer data. */
function idForReport(value: unknown): string | undefined {
  return typeof value === 'string' ? value.slice(0, 128) : undefined;
}

interface LineResult {
  expectedLine: number | null;
  issues: PricingIssue[];
}

async function checkLine(
  line: unknown,
  index: number,
  lookup: (productId: string) => Promise<ProductPriceInfo | null>,
): Promise<LineResult> {
  if (!isPlainObject(line)) {
    return { expectedLine: null, issues: [issue({ type: 'invalid-line', line: index })] };
  }
  const productId = line.productId;
  if (!isValidProductId(productId)) {
    return {
      expectedLine: null,
      issues: [issue({ type: 'invalid-product-id', line: index, productId: idForReport(productId) })],
    };
  }

  const issues: PricingIssue[] = [];
  const quantity = line.productQuantity;
  const validQuantity = typeof quantity === 'number' && Number.isInteger(quantity) && quantity >= 1;
  if (!validQuantity) issues.push(issue({ type: 'invalid-quantity', line: index, productId }));

  const recordedLine = finiteNumber(line.totalPrice);
  if (recordedLine === null) issues.push(issue({ type: 'invalid-line-total', line: index, productId }));

  let product: ProductPriceInfo | null;
  try {
    product = await lookup(productId);
  } catch (error) {
    issues.push(issue({ type: 'lookup-failed', line: index, productId, message: errorText(error) }));
    return { expectedLine: null, issues };
  }
  if (!product) {
    issues.push(issue({ type: 'product-missing', line: index, productId }));
    return { expectedLine: null, issues };
  }
  if (product.archived === true) issues.push(issue({ type: 'product-archived', line: index, productId }));

  const unit = expectedUnitPrice(product);
  if (unit === null) {
    issues.push(issue({ type: 'invalid-product-price', line: index, productId }));
    return { expectedLine: null, issues };
  }
  if (!validQuantity) return { expectedLine: null, issues };

  const expectedLine = unit * (quantity as number);
  if (recordedLine !== null && !amountsMatch(expectedLine, recordedLine)) {
    issues.push(issue({
      type: 'line-total-mismatch',
      line: index,
      productId,
      expected: roundMoney(expectedLine),
      recorded: recordedLine,
    }));
  }
  return { expectedLine, issues };
}

/**
 * Compares an order with the catalog. Every line is checked independently: a
 * failed product read or an unexpected error becomes an issue on that line
 * and the other lines are still checked. Each product is read at most once.
 */
export async function checkOrderPricing(
  order: Record<string, unknown>,
  lookup: ProductLookup,
): Promise<PricingResult> {
  const issues: PricingIssue[] = [];
  const recordedTotal = finiteNumber(order.totalPrice);
  if (recordedTotal === null) issues.push(issue({ type: 'invalid-order-total' }));

  const products = order.products;
  if (!Array.isArray(products) || products.length === 0) {
    issues.push(issue({ type: 'invalid-products' }));
    return { recordedTotal, expectedSubtotal: null, matches: false, issues, lineCount: 0 };
  }

  if (order.itemCount !== undefined && order.itemCount !== products.length) {
    issues.push(issue({
      type: 'item-count-mismatch',
      expected: products.length,
      recorded: finiteNumber(order.itemCount) ?? undefined,
    }));
  }

  const reads = new Map<string, Promise<ProductPriceInfo | null>>();
  const cachedLookup = (productId: string): Promise<ProductPriceInfo | null> => {
    let pending = reads.get(productId);
    if (!pending) {
      pending = lookup(productId);
      reads.set(productId, pending);
    }
    return pending;
  };

  const lines = await Promise.all(products.map(async (line, index): Promise<LineResult> => {
    try {
      return await checkLine(line, index, cachedLookup);
    } catch (error) {
      return {
        expectedLine: null,
        issues: [issue({ type: 'line-check-failed', line: index, message: errorText(error) })],
      };
    }
  }));

  let expected = 0;
  let complete = true;
  for (const result of lines) {
    issues.push(...result.issues);
    if (result.expectedLine === null) {
      complete = false;
    } else {
      expected += result.expectedLine;
    }
  }

  const expectedSubtotal = complete ? roundMoney(expected) : null;
  if (complete && recordedTotal !== null && !amountsMatch(expected, recordedTotal)) {
    issues.push(issue({ type: 'subtotal-mismatch', expected: roundMoney(expected), recorded: recordedTotal }));
  }

  return {
    recordedTotal,
    expectedSubtotal,
    matches: issues.length === 0,
    issues,
    lineCount: products.length,
  };
}
