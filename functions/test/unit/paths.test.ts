import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import type { Auth } from 'firebase-admin/auth';

import { businessPaths, ORDER_TRIGGER_DOCUMENT, platformPaths, tenantKey } from '../../src/lib/paths';
import { authFor, tenantOfToken } from '../../src/lib/tenantAuth';
import { auditDocument } from '../../src/services/auditLog';

describe('paths (mirror lib/core/firestore/firestore_paths.dart)', () => {
  const babli = businessPaths('babli');

  it('puts the store data under Businesses/{bid}', () => {
    assert.equal(babli.businessDoc, 'Businesses/babli');
    assert.equal(babli.products, 'Businesses/babli/Products');
    assert.equal(babli.product('p1'), 'Businesses/babli/Products/p1');
    assert.equal(babli.users, 'Businesses/babli/Users');
    assert.equal(babli.user('u1'), 'Businesses/babli/Users/u1');
    assert.equal(babli.cart('u1'), 'Businesses/babli/Users/u1/Cart');
    assert.equal(babli.favorites('u1'), 'Businesses/babli/Users/u1/Favorites');
    assert.equal(babli.orders, 'Businesses/babli/Orders');
    assert.equal(babli.order('o1'), 'Businesses/babli/Orders/o1');
    assert.equal(babli.orderAudits, 'Businesses/babli/OrderAudits');
    assert.equal(babli.orderAudit('o1'), 'Businesses/babli/OrderAudits/o1');
    assert.equal(babli.auditLog, 'Businesses/babli/AuditLog');
    assert.equal(babli.admin('u1'), 'Businesses/babli/Admins/u1');
    assert.equal(businessPaths('acme').order('o1'), 'Businesses/acme/Orders/o1');
  });

  it('maps tenants to Tenants/{tenantId or _default}', () => {
    assert.equal(tenantKey(''), '_default');
    assert.equal(tenantKey('acme-x1y2z'), 'acme-x1y2z');
    assert.equal(platformPaths.tenant(tenantKey('')), 'Tenants/_default');
    assert.equal(platformPaths.platformAdmin('sa1'), 'PlatformAdmins/sa1');
  });

  it('triggers onOrderCreated on the business orders', () => {
    assert.equal(ORDER_TRIGGER_DOCUMENT, 'Businesses/{businessId}/Orders/{orderId}');
  });
});

describe('tenantAuth', () => {
  const tenantAuths: string[] = [];
  const base = {
    tenantManager: () => ({
      authForTenant: (tenantId: string) => {
        tenantAuths.push(tenantId);
        return { tenantId };
      },
    }),
  } as unknown as Auth;

  it("authFor('') is the project-level Auth; any other tenant id gets its tenant-scoped Auth", () => {
    assert.equal(authFor('', base), base);
    assert.deepEqual(tenantAuths, []);
    assert.deepEqual(authFor('acme-x1y2z', base), { tenantId: 'acme-x1y2z' });
    assert.deepEqual(tenantAuths, ['acme-x1y2z']);
  });

  it("reads firebase.tenant from a token, '' when absent", () => {
    assert.equal(tenantOfToken({ firebase: { tenant: 'acme-x1y2z' } }), 'acme-x1y2z');
    assert.equal(tenantOfToken({ firebase: {} }), '');
    assert.equal(tenantOfToken({}), '');
    assert.equal(tenantOfToken(undefined), '');
    assert.equal(tenantOfToken({ firebase: { tenant: 7 } }), '');
  });
});

describe('auditDocument (Businesses/{bid}/AuditLog entry shape)', () => {
  it('uses the spec §0.1 shape: action, actorUid, actorRole, businessId, target, details, createdAt', () => {
    const entry = auditDocument({
      businessId: 'babli', action: 'deleteUserAccount', actorUid: 'a1', targetUid: 'u1', details: { authDeleted: true },
    }, 'TS');
    assert.deepEqual(entry, {
      action: 'deleteUserAccount',
      actorUid: 'a1',
      actorRole: 'admin',
      businessId: 'babli',
      target: { type: 'user', id: 'u1' },
      details: { authDeleted: true },
      createdAt: 'TS',
    });
  });
});
