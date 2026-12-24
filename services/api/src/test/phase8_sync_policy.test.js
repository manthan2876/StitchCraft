import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  sanitizeSyncPayload,
  assertShopUpdateAllowed,
  isShopUpdateAllowed,
} from '../config/syncPolicy.js';

describe('Phase 8: Sync write protection and shop authorization', () => {
  it('strips tenant, ownership, audit, and auth fields from sync payloads', () => {
    const payload = sanitizeSyncPayload({
      id: 'local-record-1',
      shopId: 'attacker-shop',
      shop_id: 'attacker-shop',
      version: 99,
      seq: 99,
      ownerId: 'owner-1',
      supabaseId: 'user-1',
      role: 'owner',
      delegatedToShopId: 'attacker-shop',
      name: 'Valid customer',
      nested: {
        shopId: 'attacker-shop',
        version: 3,
        note: 'keep',
      },
      items: [{ shopId: 'attacker-shop', price: 100 }],
      base_version: 2,
    });

    assert.equal(payload.id, 'local-record-1');
    assert.equal(payload.name, 'Valid customer');
    assert.equal(payload.base_version, 2);
    assert.equal(payload.nested.note, 'keep');
    assert.equal(payload.items[0].price, 100);
    assert.equal(payload.shopId, undefined);
    assert.equal(payload.shop_id, undefined);
    assert.equal(payload.version, undefined);
    assert.equal(payload.seq, undefined);
    assert.equal(payload.ownerId, undefined);
    assert.equal(payload.supabaseId, undefined);
    assert.equal(payload.role, undefined);
    assert.equal(payload.delegatedToShopId, undefined);
    assert.equal(payload.nested.shopId, undefined);
    assert.equal(payload.nested.version, undefined);
    assert.equal(payload.items[0].shopId, undefined);
  });

  it('returns non-object payloads unchanged', () => {
    assert.equal(sanitizeSyncPayload(null), null);
    assert.equal(sanitizeSyncPayload('orders'), 'orders');
  });

  it('allows only the shop owner to update shop settings through sync', () => {
    assert.equal(isShopUpdateAllowed({ role: 'owner' }), true);
    assert.equal(isShopUpdateAllowed({ role: 'OWNER' }), true);
    assert.equal(isShopUpdateAllowed({ role: 'manager' }), false);
    assert.equal(isShopUpdateAllowed({ role: 'staff' }), false);
    assert.equal(isShopUpdateAllowed(null), false);

    assert.doesNotThrow(() => assertShopUpdateAllowed({ role: 'owner' }));

    for (const role of ['manager', 'staff', 'karigar', 'tailor']) {
      assert.throws(
        () => assertShopUpdateAllowed({ role }),
        (error) => {
          assert.equal(error.statusCode, 403);
          assert.equal(error.code, 'SHOP_UPDATE_FORBIDDEN');
          return true;
        },
      );
    }
  });
});
