import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import {
  amountsMatch,
  checkOrderPricing,
  expectedUnitPrice,
  roundMoney,
  type ProductPriceInfo,
} from '../../src/lib/pricing';

/** In-memory catalog; counts reads per product. */
function catalog(products: Record<string, ProductPriceInfo>, failing: string[] = []) {
  const reads: Record<string, number> = {};
  const lookup = async (productId: string): Promise<ProductPriceInfo | null> => {
    reads[productId] = (reads[productId] ?? 0) + 1;
    if (failing.includes(productId)) throw new Error(`read of ${productId} failed`);
    return products[productId] ?? null;
  };
  return { lookup, reads };
}

/** A cart line as checkout writes it (ProductOrderedModel.toMap). */
function line(productId: string, quantity: number, totalPrice: number, productPrice = 0) {
  return {
    productId,
    productTitle: 'T',
    productQuantity: quantity,
    productColor: 'Red',
    productSize: 'M',
    productPrice,
    totalPrice,
    productImage: 'https://example.invalid/i.png',
    createdDate: '2026-10-20 10:00:00.000',
    id: 'cart1',
  };
}

const shop = {
  dress: { price: 100, discountedPrice: 80 },
  shirt: { price: 50, discountedPrice: 0 },
  scarf: { price: 19.99, discountedPrice: 0 },
  old: { price: 30, discountedPrice: 0, archived: true },
  broken: { price: 'n/a', discountedPrice: 0 },
};

describe('expectedUnitPrice (ProductPriceHelper.provideCurrentPrice)', () => {
  it('uses discountedPrice unless it is 0', () => {
    assert.equal(expectedUnitPrice({ price: 100, discountedPrice: 80 }), 80);
    assert.equal(expectedUnitPrice({ price: 100, discountedPrice: 0 }), 100);
  });

  it('treats a missing discountedPrice as no discount', () => {
    assert.equal(expectedUnitPrice({ price: 100 }), 100);
    assert.equal(expectedUnitPrice({ price: 100, discountedPrice: null }), 100);
  });

  it('returns null when the catalog prices are not numbers', () => {
    assert.equal(expectedUnitPrice({ price: '100', discountedPrice: 0 }), null);
    assert.equal(expectedUnitPrice({ price: 100, discountedPrice: '80' }), null);
    assert.equal(expectedUnitPrice({}), null);
  });
});

describe('amountsMatch / roundMoney', () => {
  it('ignores float noise but not a cent', () => {
    assert.equal(amountsMatch(19.99 * 3, 59.97), true);
    assert.equal(amountsMatch(0.1 + 0.2, 0.3), true);
    assert.equal(amountsMatch(10, 10.01), false);
    assert.equal(roundMoney(19.99 * 3), 59.97);
  });
});

describe('checkOrderPricing', () => {
  it('matches an order priced like checkout (discounted price x quantity)', async () => {
    const { lookup } = catalog(shop);
    const order = {
      products: [line('dress', 2, 160, 100), line('shirt', 1, 50, 50), line('scarf', 3, 19.99 * 3, 19.99)],
      itemCount: 3,
      totalPrice: 160 + 50 + 19.99 * 3,
    };
    const result = await checkOrderPricing(order, lookup);
    assert.deepEqual(result.issues, []);
    assert.equal(result.matches, true);
    assert.equal(result.expectedSubtotal, 269.97);
    assert.equal(result.recordedTotal, 160 + 50 + 19.99 * 3);
    assert.equal(result.lineCount, 3);
  });

  it('flags a line totalled with the list price instead of the discounted price', async () => {
    const { lookup } = catalog(shop);
    const result = await checkOrderPricing({ products: [line('dress', 2, 200, 100)], itemCount: 1, totalPrice: 200 }, lookup);
    assert.equal(result.matches, false);
    assert.deepEqual(result.issues, [
      { type: 'line-total-mismatch', line: 0, productId: 'dress', expected: 160, recorded: 200 },
      { type: 'subtotal-mismatch', expected: 160, recorded: 200 },
    ]);
    assert.equal(result.expectedSubtotal, 160);
  });

  it('flags a subtotal that does not add up even when every line matches', async () => {
    const { lookup } = catalog(shop);
    const result = await checkOrderPricing({ products: [line('shirt', 2, 100)], itemCount: 1, totalPrice: 90 }, lookup);
    assert.deepEqual(result.issues, [{ type: 'subtotal-mismatch', expected: 100, recorded: 90 }]);
  });

  it('records missing, archived and unpriceable products; the subtotal is unknown then', async () => {
    const { lookup } = catalog(shop);
    const order = {
      products: [line('ghost', 1, 10), line('old', 1, 30), line('broken', 1, 5), line('shirt', 1, 50)],
      itemCount: 4,
      totalPrice: 95,
    };
    const result = await checkOrderPricing(order, lookup);
    assert.equal(result.matches, false);
    assert.equal(result.expectedSubtotal, null);
    assert.deepEqual(result.issues, [
      { type: 'product-missing', line: 0, productId: 'ghost' },
      { type: 'product-archived', line: 1, productId: 'old' },
      { type: 'invalid-product-price', line: 2, productId: 'broken' },
    ]);
  });

  it('prices an archived product but still reports it', async () => {
    const { lookup } = catalog(shop);
    const result = await checkOrderPricing({ products: [line('old', 2, 60)], itemCount: 1, totalPrice: 60 }, lookup);
    assert.equal(result.expectedSubtotal, 60);
    assert.deepEqual(result.issues, [{ type: 'product-archived', line: 0, productId: 'old' }]);
  });

  it('rejects unsafe product ids without reading them', async () => {
    const { lookup, reads } = catalog(shop);
    const result = await checkOrderPricing({
      products: [line('../Users/x', 1, 1), { ...line('shirt', 1, 50), productId: 42 }, 'not a line'],
      totalPrice: 51,
    }, lookup);
    assert.deepEqual(result.issues, [
      { type: 'invalid-product-id', line: 0, productId: '../Users/x' },
      { type: 'invalid-product-id', line: 1 },
      { type: 'invalid-line', line: 2 },
    ]);
    assert.deepEqual(reads, {});
  });

  it('reports invalid quantities and line totals', async () => {
    const { lookup } = catalog(shop);
    const result = await checkOrderPricing({
      products: [line('shirt', 0, 0), line('shirt', 1.5, 75), { ...line('shirt', 1, 50), totalPrice: '50' }],
      itemCount: 3,
      totalPrice: 125,
    }, lookup);
    assert.deepEqual(result.issues, [
      { type: 'invalid-quantity', line: 0, productId: 'shirt' },
      { type: 'invalid-quantity', line: 1, productId: 'shirt' },
      { type: 'invalid-line-total', line: 2, productId: 'shirt' },
    ]);
    assert.equal(result.expectedSubtotal, null);
  });

  it('keeps checking the other lines when one product read fails', async () => {
    const { lookup } = catalog(shop, ['dress']);
    const result = await checkOrderPricing({
      products: [line('dress', 1, 80), line('shirt', 1, 49)],
      itemCount: 2,
      totalPrice: 129,
    }, lookup);
    assert.deepEqual(result.issues, [
      { type: 'lookup-failed', line: 0, productId: 'dress', message: 'read of dress failed' },
      { type: 'line-total-mismatch', line: 1, productId: 'shirt', expected: 50, recorded: 49 },
    ]);
  });

  it('turns an unexpected error inside one line into an issue on that line', async () => {
    const { lookup } = catalog(shop);
    const exploding = new Proxy({}, { get() { throw new Error('bad line'); } });
    const result = await checkOrderPricing({ products: [exploding, line('shirt', 1, 50)], itemCount: 2, totalPrice: 50 }, lookup);
    assert.deepEqual(result.issues, [{ type: 'line-check-failed', line: 0, message: 'bad line' }]);
  });

  it('reads each product once even when it is on several lines', async () => {
    const { lookup, reads } = catalog(shop);
    await checkOrderPricing({ products: [line('shirt', 1, 50), line('shirt', 2, 100), line('dress', 1, 80)], itemCount: 3, totalPrice: 230 }, lookup);
    assert.deepEqual(reads, { shirt: 1, dress: 1 });
  });

  it('flags an order without products, a bad total and a wrong itemCount', async () => {
    const { lookup } = catalog(shop);
    assert.deepEqual((await checkOrderPricing({ products: [], totalPrice: 0 }, lookup)).issues, [{ type: 'invalid-products' }]);
    const noTotal = await checkOrderPricing({ products: [line('shirt', 1, 50)], itemCount: 1 }, lookup);
    assert.deepEqual(noTotal.issues, [{ type: 'invalid-order-total' }]);
    assert.equal(noTotal.recordedTotal, null);
    const wrongCount = await checkOrderPricing({ products: [line('shirt', 1, 50)], itemCount: 2, totalPrice: 50 }, lookup);
    assert.deepEqual(wrongCount.issues, [{ type: 'item-count-mismatch', expected: 1, recorded: 2 }]);
  });

  it('never puts undefined values into issues (Firestore rejects them)', async () => {
    const { lookup } = catalog(shop);
    const result = await checkOrderPricing({ products: [{ productId: null }], itemCount: 'x', totalPrice: 1 }, lookup);
    for (const entry of result.issues) {
      for (const value of Object.values(entry)) assert.notEqual(value, undefined);
    }
  });
});
