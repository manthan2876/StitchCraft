import express from 'express';
const router = express.Router();
import {
  createOrder,
  getOrders,
  getOrderById,
  getOrderByIdPublic,
  generateShareToken,
  revokeShareToken,
  updateOrder,
  recordOrderPayment,
  recordOrderRefund,
  deleteOrder,
  addNoteToOrder,
  delegateOrder,
  revokeDelegation,
  submitPublicPaymentProof,
  reconcilePaymentProof,
} from '../controllers/orderController.js';
import { protect, authorize, requirePermission, requireAnyPermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';
import { enforceMutationIdempotency } from '../middleware/mutationMiddleware.js';
import {
  validateObjectIdParam,
  validateShareTokenParam,
  publicInvoiceLimiter,
} from '../middleware/securityMiddleware.js';
import {
  validateOrderCreateRequest,
  validateOrderUpdateRequest,
  validatePaymentRequest,
} from '../middleware/validationMiddleware.js';

// Public guest invoice details route (strictly by opaque shareToken only - P0-01)
router.get('/public/:token', publicInvoiceLimiter, validateShareTokenParam('token'), getOrderByIdPublic);
router.post('/public/:token/proof', publicInvoiceLimiter, validateShareTokenParam('token'), submitPublicPaymentProof);

router.use(protect); // Secure remaining routes in this module
router.use(enforceMutationIdempotency('orders'));

router.route('/')
  .post(requirePermission(PERMISSIONS.ORDERS_CREATE), validateOrderCreateRequest, createOrder)
  .get(requireAnyPermission(PERMISSIONS.ORDERS_READ, PERMISSIONS.ASSIGNED_ORDERS_READ), getOrders);

router.route('/:id')
  .get(requireAnyPermission(PERMISSIONS.ORDERS_READ, PERMISSIONS.ASSIGNED_ORDERS_READ), getOrderById)
  .put(requireAnyPermission(PERMISSIONS.ORDERS_UPDATE, PERMISSIONS.ASSIGNED_ORDERS_UPDATE_STAGE), validateOrderUpdateRequest, updateOrder)
  .delete(authorize('owner'), deleteOrder);

router.post('/:id/payments', requirePermission(PERMISSIONS.PAYMENTS_CREATE), validatePaymentRequest, recordOrderPayment);
router.post('/:id/refunds', authorize('owner', 'manager'), recordOrderRefund);
router.post('/:id/payments/refund', authorize('owner', 'manager'), recordOrderRefund);
router.post('/:id/notes', requireAnyPermission(PERMISSIONS.ORDERS_UPDATE, PERMISSIONS.ASSIGNED_ORDERS_UPDATE_STAGE), addNoteToOrder);
router.post('/:id/share-token', requirePermission(PERMISSIONS.ORDERS_UPDATE), generateShareToken);
router.post('/:id/revoke-share-token', requirePermission(PERMISSIONS.ORDERS_UPDATE), revokeShareToken);
router.post('/:id/share-token/revoke', requirePermission(PERMISSIONS.ORDERS_UPDATE), revokeShareToken);
router.post('/:id/delegate', requirePermission(PERMISSIONS.ORDERS_UPDATE), delegateOrder);
router.post('/:id/revoke-delegation', requirePermission(PERMISSIONS.ORDERS_UPDATE), revokeDelegation);
router.post('/:id/reconcile-proof', authorize('owner', 'manager'), reconcilePaymentProof);

export default router;
