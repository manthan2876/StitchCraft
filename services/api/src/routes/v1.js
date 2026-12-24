import { Router } from 'express';
import { attachRequestId } from '../config/apiError.js';
import { protect } from '../middleware/authMiddleware.js';
import * as meController from '../controllers/v1/meController.js';
import * as garmentsController from '../controllers/v1/garmentsController.js';
import * as ordersController from '../controllers/v1/ordersController.js';
import * as paymentsController from '../controllers/v1/paymentsController.js';
import * as photosController from '../controllers/v1/photosController.js';
import * as syncController from '../controllers/v1/sync.js';
import * as customersController from '../controllers/v1/customersController.js';
import * as calendarController from '../controllers/v1/calendarController.js';
import * as shareLinksController from '../controllers/v1/shareLinksController.js';
import * as accountController from '../controllers/v1/accountController.js';
import * as publicInvoiceController from '../controllers/v1/publicInvoiceController.js';
import { getUploadUrl } from '../controllers/uploadController.js';

const router = Router();

// Public liveness endpoint; every other /v1 route requires a signed-in user.
router.get('/health', (_req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// Public invoice lookup; it deliberately has no bearer token and exposes no private fields.
router.get('/public/invoices/:token', publicInvoiceController.getPublicInvoice);

router.use(attachRequestId);
router.use(protect);

// Profile & shop bootstrap
router.post('/me/bootstrap', meController.bootstrapMe);
router.get('/me', meController.getMe);
router.patch('/me', meController.patchMe);

// Garments
router.get('/garments', garmentsController.listGarments);
router.post('/garments', garmentsController.createGarment);
router.get('/garments/:id/conflict', garmentsController.getGarmentConflict);
router.patch('/garments/:id', garmentsController.patchGarment);
router.post('/garments/:id/alteration', garmentsController.alterGarment);

// Customers
router.get('/customers', customersController.listCustomers);
router.post('/customers', customersController.createCustomer);
router.get('/customers/:id', customersController.getCustomer);
router.patch('/customers/:id', customersController.patchCustomer);
router.delete('/customers/:id', customersController.deleteCustomer);

// Calendar
router.get('/today', calendarController.getToday);
router.get('/calendar/load', calendarController.getCalendar);

// Orders
router.get('/orders', ordersController.listOrders);
router.post('/orders', ordersController.createOrder);
router.get('/orders/:id', ordersController.getOrder);
router.patch('/orders/:id', ordersController.patchOrder);
router.post('/orders/:id/payments', paymentsController.recordPayment);
router.get('/orders/:id/payments', paymentsController.listPayments);

// Invoice links
router.post('/orders/:id/share-link', shareLinksController.createShareLink);
router.delete('/orders/:id/share-link', shareLinksController.revokeOrderShareLink);

// Balances (view enforced by RLS)
router.get('/balances', async (req, res) => {
  const { createPerUserClient } = await import('../config/supabase.js');
  const client = createPerUserClient(req.supabaseToken);
  const { data, error } = await client.from('order_balances').select('*').order('balance_paise', { ascending: false });
  if (error) {
    return res.status(500).json({ error: { code: 'BALANCES_FAILED', message: error.message, details: [], requestId: req.requestId } });
  }
  res.json({ data: { balances: data || [] }, requestId: req.requestId });
});

// Media
router.post('/uploads', getUploadUrl);
router.post('/garments/:id/photos', photosController.attachPhoto);
router.get('/photos/:id/url', photosController.getPhotoUrl);
router.delete('/photos/:id', photosController.deletePhoto);

// Account
router.get('/account/export', accountController.exportAccount);
router.delete('/account', accountController.deleteAccount);

// Sync
router.post('/sync/push', syncController.pushMutations);
router.get('/sync/changes', syncController.listChanges);

export default router;
