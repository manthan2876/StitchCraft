import rateLimit from 'express-rate-limit';
import { Router } from 'express';
import { attachRequestId } from '../config/apiError.js';
import { protect } from '../middleware/authMiddleware.js';
import { requestLogger } from '../middleware/requestLogger.js';
import * as meController from '../controllers/v1/meController.js';
import * as dashboardController from '../controllers/v1/dashboardController.js';
import * as garmentsController from '../controllers/v1/garmentsController.js';
import * as garmentCatalogController from '../controllers/v1/garmentCatalogController.js';
import * as ordersController from '../controllers/v1/ordersController.js';
import * as paymentsController from '../controllers/v1/paymentsController.js';
import * as photosController from '../controllers/v1/photosController.js';
import * as syncController from '../controllers/v1/sync.js';
import * as customersController from '../controllers/v1/customersController.js';
import * as householdsController from '../controllers/v1/householdsController.js';
import * as measurementsController from '../controllers/v1/measurementsController.js';
import * as calendarController from '../controllers/v1/calendarController.js';
import * as shareLinksController from '../controllers/v1/shareLinksController.js';
import * as accountController from '../controllers/v1/accountController.js';
import * as publicInvoiceController from '../controllers/v1/publicInvoiceController.js';
import * as shopsController from '../controllers/v1/shopsController.js';
import * as authExtrasController from '../controllers/v1/authExtrasController.js';
import * as notificationsController from '../controllers/v1/notificationsController.js';
import * as expensesController from '../controllers/v1/expensesController.js';
import { getUploadUrl, getViewUrl } from '../controllers/uploadController.js';

const router = Router();

// Public liveness endpoint; every other /v1 route requires a signed-in user.
router.get('/health', (_req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// Readiness endpoint verifying database reachability.
router.get('/ready', async (_req, res) => {
  try {
    const { supabase } = await import('../config/supabase.js');
    const { error } = await supabase.from('shops').select('id').limit(1);
    if (error) return res.status(503).json({ status: 'degraded', db: 'error', message: error.message });
    return res.json({ status: 'ok', db: 'ok', timestamp: new Date().toISOString() });
  } catch (err) {
    return res.status(503).json({ status: 'degraded', db: 'unreachable', message: err.message });
  }
});

const authSensitiveLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 30,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: { code: 'RATE_LIMITED', message: 'Too many authentication requests. Please try again later.' } },
});

const syncLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 1200,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: { code: 'RATE_LIMITED', message: 'Too many sync requests. Please slow down.' } },
});

const publicInvoiceLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 30,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: { code: 'RATE_LIMITED', message: 'Too many invoice requests. Please try again shortly.' } },
});

// Public invoice lookup; rate-limited, no bearer token, exposes no private fields.
router.get('/public/invoices/:token', publicInvoiceLimiter, publicInvoiceController.getPublicInvoice);

// Public rate-limited resend verification fallback
router.post('/auth/resend-verification', authSensitiveLimiter, authExtrasController.resendVerification);

router.use(attachRequestId);
router.use(requestLogger);
router.use(protect);

// Auth extras (authenticated)
router.put('/auth/update-password', authSensitiveLimiter, authExtrasController.updatePassword);

// Profile, dashboard & shop bootstrap / management
router.post('/me/bootstrap', meController.bootstrapMe);
router.get('/me', meController.getMe);
router.patch('/me', meController.patchMe);
router.get('/dashboard/summary', dashboardController.getDashboardSummary);
router.post('/shops', shopsController.createShop);
router.put('/shops/:id', shopsController.updateShop);
router.delete('/shops/:id', shopsController.deleteShop);

// Notifications & device push tokens
router.get('/notifications', notificationsController.listNotifications);
router.put('/notifications/mark-read', notificationsController.markAllRead);
router.put('/notifications/:id/read', notificationsController.markOneRead);
router.post('/notifications/device-tokens', notificationsController.registerDeviceToken);
router.delete('/notifications/device-tokens/:token', notificationsController.deleteDeviceToken);

// Ledger expenses
router.get('/ledger/expenses', expensesController.listExpenses);
router.post('/ledger/expenses', expensesController.createExpense);
router.put('/ledger/expenses/:id', expensesController.updateExpense);
router.delete('/ledger/expenses/:id', expensesController.deleteExpense);

// Garment catalog (rate card & measurement templates)
router.get('/garment-catalog', garmentCatalogController.listCatalog);
router.post('/garment-catalog', garmentCatalogController.createCatalogItem);
router.patch('/garment-catalog/:id', garmentCatalogController.patchCatalogItem);
router.delete('/garment-catalog/:id', garmentCatalogController.deleteCatalogItem);

// Garments
router.get('/garments', garmentsController.listGarments);
router.post('/garments', garmentsController.createGarment);
router.get('/garments/:id/conflict', garmentsController.getGarmentConflict);
router.patch('/garments/:id', garmentsController.patchGarment);
router.post('/garments/:id/alteration', garmentsController.alterGarment);

// Households (families)
router.get('/households', householdsController.listHouseholds);
router.post('/households', householdsController.createHousehold);
router.get('/households/:id', householdsController.getHousehold);
router.patch('/households/:id', householdsController.patchHousehold);
router.delete('/households/:id', householdsController.deleteHousehold);

// Customers
router.get('/customers', customersController.listCustomers);
router.post('/customers', customersController.createCustomer);
router.get('/customers/:id', customersController.getCustomer);
router.patch('/customers/:id', customersController.patchCustomer);
router.delete('/customers/:id', customersController.deleteCustomer);

// Written measurements
router.get('/measurements', measurementsController.listMeasurements);
router.get('/customers/:id/measurements', measurementsController.listCustomerMeasurements);
router.post('/customers/:id/measurements', measurementsController.createCustomerMeasurement);
router.patch('/measurements/:id', measurementsController.patchMeasurement);
router.delete('/measurements/:id', measurementsController.deleteMeasurement);

// Calendar
router.get('/today', calendarController.getToday);
router.get('/calendar/load', calendarController.getCalendar);

// Orders
router.get('/orders', ordersController.listOrders);
router.post('/orders', ordersController.createOrder);
router.get('/orders/:id', ordersController.getOrder);
router.patch('/orders/:id', ordersController.patchOrder);
router.post('/orders/:id/cancel', ordersController.cancelOrder);
router.delete('/orders/:id', ordersController.deleteOrder);
router.get('/payments', paymentsController.listShopPayments);
router.post('/orders/:id/payments', paymentsController.recordPayment);
router.get('/orders/:id/payments', paymentsController.listPayments);

// Invoice links
router.post('/orders/:id/share-link', shareLinksController.createShareLink);
router.delete('/orders/:id/share-link', shareLinksController.revokeOrderShareLink);

// Balances (view enforced by RLS, paginated)
router.get('/balances', async (req, res) => {
  const { createPerUserClient } = await import('../config/supabase.js');
  const client = createPerUserClient(req.supabaseToken);
  const limit = Math.min(Math.max(Number(req.query.limit) || 50, 1), 200);
  const offset = Math.max(Number(req.query.offset) || 0, 0);
  const onlyPending = String(req.query.onlyPending || '').toLowerCase() === 'true';

  let query = client
    .from('order_balances')
    .select('*', { count: 'exact' })
    .order('balance_paise', { ascending: false })
    .range(offset, offset + limit - 1);

  if (onlyPending) {
    query = query.gt('balance_paise', 0);
  }

  const { data, error, count } = await query;
  if (error) {
    return res.status(500).json({ error: { code: 'BALANCES_FAILED', message: error.message, details: [], requestId: req.requestId } });
  }
  const rows = data || [];
  const total = count ?? rows.length;
  res.json({
    data: {
      balances: rows,
      total,
      limit,
      offset,
      hasMore: offset + rows.length < total,
    },
    requestId: req.requestId,
  });
});

// Media
router.post('/uploads', getUploadUrl);
router.get('/upload/view-url', getViewUrl);
router.post('/garments/:id/photos', photosController.attachPhoto);
router.get('/photos/:id/url', photosController.getPhotoUrl);
router.delete('/photos/:id', photosController.deletePhoto);

// Account
router.get('/account/export', accountController.exportAccount);
router.post('/account/import', accountController.importAccount);
router.delete('/account', accountController.deleteAccount);

// Sync
router.post('/sync/push', syncLimiter, syncController.pushMutations);
router.get('/sync/changes', syncLimiter, syncController.listChanges);

export default router;
