import express from 'express';
const router = express.Router();
import {
  createInventoryItem,
  getInventory,
  getInventoryItemById,
  updateInventoryItem,
  deleteInventoryItem,
  adjustInventoryItem,
  getInventoryItemMovements,
  reconcileInventoryItem,
} from '../controllers/inventoryController.js';
import { protect, authorize, requirePermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';
import { validateInventoryRequest } from '../middleware/validationMiddleware.js';
import { enforceMutationIdempotency } from '../middleware/mutationMiddleware.js';

router.use(protect); // Require auth for all inventory endpoints
router.use(enforceMutationIdempotency('inventory'));

router.route('/')
  .post(requirePermission(PERMISSIONS.INVENTORY_MANAGE), validateInventoryRequest, createInventoryItem)
  .get(requirePermission(PERMISSIONS.INVENTORY_READ), getInventory);

router.route('/:id')
  .get(requirePermission(PERMISSIONS.INVENTORY_READ), getInventoryItemById)
  .put(requirePermission(PERMISSIONS.INVENTORY_MANAGE), validateInventoryRequest, updateInventoryItem)
  .delete(authorize('owner'), deleteInventoryItem);

router.post('/:id/adjust', requirePermission(PERMISSIONS.INVENTORY_MANAGE), adjustInventoryItem);
router.get('/:id/movements', requirePermission(PERMISSIONS.INVENTORY_READ), getInventoryItemMovements);
router.get('/:id/reconciliation', requirePermission(PERMISSIONS.INVENTORY_READ), reconcileInventoryItem);

export default router;
