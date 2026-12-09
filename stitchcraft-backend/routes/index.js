/* routes/index.js */
import { Router } from 'express';
import { supabase } from '../config/supabase.js';
import authRoutes from './authRoutes.js';
import dashboardRoutes from './dashboardRoutes.js';
import shopRoutes from './shopRoutes.js';
import customerRoutes from './customerRoutes.js';
import orderRoutes from './orderRoutes.js';
import ledgerRoutes from './ledgerRoutes.js';
import deliveryRoutes from './deliveryRoutes.js';
import notificationRoutes from './notificationRoutes.js';
import karigarRoutes from './karigarRoutes.js';
import machineRoutes from './machineRoutes.js';
import inventoryRoutes from './inventoryRoutes.js';
import staffRoutes from './staffRoutes.js';
import uploadRoutes from './uploadRoutes.js';
import repairRoutes from './repairRoutes.js';
import syncRoutes from './syncRoutes.js';
import reportRoutes from './reportRoutes.js';
import { destructiveLimiter } from '../middleware/securityMiddleware.js';

const router = Router();

// Keep destructive HTTP methods bounded across every resource route.
router.use((req, res, next) => (
  req.method === 'DELETE' ? destructiveLimiter(req, res, next) : next()
));

// Basic status check route
router.get('/status', (req, res) => {
  res.json({ status: "Tailor's App API is running smoothly" });
});

export const createHealthHandler = (client = supabase) => async (req, res) => {
  const timestamp = new Date().toISOString();
  try {
    const { error } = await client
      .from('app_records')
      .select('source_id')
      .limit(1);

    if (error) {
      return res.status(503).json({ status: 'degraded', timestamp });
    }

    return res.status(200).json({ status: 'ok', timestamp });
  } catch {
    return res.status(503).json({ status: 'degraded', timestamp });
  }
};

// Lightweight keep-alive & DB connectivity check (GET + HEAD via Express)
router.get('/health', createHealthHandler());

// Mount modular sub-routes
router.use('/auth', authRoutes);
router.use('/dashboard', dashboardRoutes);
router.use('/shops', shopRoutes);
router.use('/customers', customerRoutes);
router.use('/orders', orderRoutes);
router.use('/ledger', ledgerRoutes);
router.use('/deliveries', deliveryRoutes);
router.use('/notifications', notificationRoutes);
router.use('/karigars', karigarRoutes);
router.use('/machines', machineRoutes);
router.use('/inventory', inventoryRoutes);
router.use('/staff', staffRoutes);
router.use('/upload', uploadRoutes);
router.use('/repairs', repairRoutes);
router.use('/sync', syncRoutes);
router.use('/reports', reportRoutes);

export default router;
