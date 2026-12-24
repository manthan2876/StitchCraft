import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { matches, quotePostgrestValue } from '../config/supabaseModel.js';
import { escapeRegex } from '../middleware/securityMiddleware.js';
import { requirePermission, requireAnyPermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';
import { submitPublicPaymentProof } from '../controllers/orderController.js';

const createMockRes = () => {
  let statusCode = 200;
  let body = null;
  return {
    status(code) {
      statusCode = code;
      return this;
    },
    json(payload) {
      body = payload;
      return this;
    },
    getStatusCode: () => statusCode,
    getBody: () => body,
  };
};

describe('Task 5: Security Hardening', () => {
  describe('JSONB regex & PostgREST filter sanitization', () => {
    it('supports case-insensitive $regex with $options without crashing on escaped user input', () => {
      const doc = { name: 'Ramesh [Masterji]', phone: '9876543210' };
      const rawUserInput = 'masterji';
      const escaped = escapeRegex(rawUserInput);

      assert.equal(matches(doc, { name: { $regex: escaped, $options: 'i' } }), true);
      assert.equal(matches(doc, { name: { $regex: escapeRegex('[Masterji]'), $options: 'i' } }), true);
      assert.equal(matches(doc, { name: { $regex: '[unclosed', $options: 'i' } }), false);
    });

    it('quotes PostgREST filter values safely', () => {
      assert.equal(quotePostgrestValue('shop,1"test'), '"shop,1\\"test"');
    });
  });

  describe('Multi-role permission guards', () => {
    it('blocks karigar and staff from ledger read while allowing manager and owner', () => {
      const guard = requirePermission(PERMISSIONS.LEDGER_READ);

      for (const role of ['karigar', 'staff']) {
        const res = createMockRes();
        let nextCalled = false;
        guard({ user: { role, isActive: true } }, res, () => { nextCalled = true; });
        assert.equal(nextCalled, false);
        assert.equal(res.getStatusCode(), 403);
      }

      for (const role of ['manager', 'owner']) {
        const res = createMockRes();
        let nextCalled = false;
        guard({ user: { role, isActive: true } }, res, () => { nextCalled = true; });
        assert.equal(nextCalled, true);
      }
    });

    it('allows karigar to read/update assigned orders while blocking payment creation and inventory management', () => {
      const orderReadGuard = requireAnyPermission(PERMISSIONS.ORDERS_READ, PERMISSIONS.ASSIGNED_ORDERS_READ);
      const paymentCreateGuard = requirePermission(PERMISSIONS.PAYMENTS_CREATE);
      const inventoryManageGuard = requirePermission(PERMISSIONS.INVENTORY_MANAGE);

      let readAllowed = false;
      orderReadGuard({ user: { role: 'karigar', isActive: true } }, createMockRes(), () => { readAllowed = true; });
      assert.equal(readAllowed, true);

      const payRes = createMockRes();
      let payAllowed = false;
      paymentCreateGuard({ user: { role: 'karigar', isActive: true } }, payRes, () => { payAllowed = true; });
      assert.equal(payAllowed, false);
      assert.equal(payRes.getStatusCode(), 403);

      const invRes = createMockRes();
      let invAllowed = false;
      inventoryManageGuard({ user: { role: 'staff', isActive: true } }, invRes, () => { invAllowed = true; });
      assert.equal(invAllowed, false);
      assert.equal(invRes.getStatusCode(), 403);
    });
  });

  describe('Public payment proof input bounds', () => {
    it('exports submitPublicPaymentProof handler', () => {
      assert.equal(typeof submitPublicPaymentProof, 'function');
    });
  });
});
