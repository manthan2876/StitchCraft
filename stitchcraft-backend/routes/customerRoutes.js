import express from 'express';
const router = express.Router();
import {
  createCustomer,
  getCustomers,
  getCustomerById,
  updateCustomer,
  deleteCustomer,
  getPendingBalances,
} from '../controllers/customerController.js';
import { protect, authorize, requirePermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';
import { validateCustomerRequest } from '../middleware/validationMiddleware.js';
import { enforceMutationIdempotency } from '../middleware/mutationMiddleware.js';

router.use(protect); // Secure all routes in this module
router.use(enforceMutationIdempotency('customers'));

// Pending balances (Udhar) route must come before /:id param match
router.get('/pending-balances', requirePermission(PERMISSIONS.CUSTOMERS_READ), getPendingBalances);

// Parity endpoint for mobile client: /customers/:id/profile (P1-01)
router.get('/:id/profile', requirePermission(PERMISSIONS.CUSTOMERS_READ), getCustomerById);

router.route('/')
  .post(requirePermission(PERMISSIONS.CUSTOMERS_CREATE), validateCustomerRequest, createCustomer)
  .get(requirePermission(PERMISSIONS.CUSTOMERS_READ), getCustomers);

router.route('/:id')
  .get(requirePermission(PERMISSIONS.CUSTOMERS_READ), getCustomerById)
  .put(requirePermission(PERMISSIONS.CUSTOMERS_UPDATE), validateCustomerRequest, updateCustomer)
  .delete(authorize('owner'), deleteCustomer);

export default router;
