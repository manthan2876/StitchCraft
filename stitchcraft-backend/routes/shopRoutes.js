import express from 'express';
const router = express.Router();
import {
  getShops,
  createShop,
  getShopById,
  updateShop,
  deleteShop,
  getPartnerTailors,
} from '../controllers/shopController.js';
import { protect, authorize, requirePermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';

router.use(protect); // Secure all routes in this module

router.get('/partners', requirePermission(PERMISSIONS.SHOP_READ), getPartnerTailors);

router.route('/')
  .get(requirePermission(PERMISSIONS.SHOP_READ), getShops)
  .post(requirePermission(PERMISSIONS.SHOP_MANAGE), createShop);

router.route('/:id')
  .get(requirePermission(PERMISSIONS.SHOP_READ), getShopById)
  .put(requirePermission(PERMISSIONS.SHOP_MANAGE), updateShop)
  .delete(authorize('owner'), deleteShop);

export default router;
