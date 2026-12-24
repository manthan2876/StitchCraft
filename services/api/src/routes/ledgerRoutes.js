import express from 'express';
const router = express.Router();
import {
  getLedgerSummary,
  getTransactions,
  getJournalEntries,
  getReconciliationReport,
} from '../controllers/ledgerController.js';
import {
  getExpenses,
  createExpense,
  updateExpense,
  deleteExpense,
} from '../controllers/expenseController.js';
import { protect, authorize, requirePermission } from '../middleware/authMiddleware.js';
import { PERMISSIONS } from '../config/permissions.js';
import { validateExpenseRequest } from '../middleware/validationMiddleware.js';

router.use(protect); // Secure all routes in this module
router.use(requirePermission(PERMISSIONS.LEDGER_READ));

router.get('/summary', getLedgerSummary);
router.get('/reconciliation', authorize('owner', 'manager'), getReconciliationReport);
router.get('/journal', getJournalEntries);
router.get('/transactions', getTransactions);
router.get('/expenses', getExpenses);
router.post('/expenses', authorize('owner', 'manager'), validateExpenseRequest, createExpense);
router.put('/expenses/:id', authorize('owner', 'manager'), updateExpense);
router.delete('/expenses/:id', authorize('owner'), deleteExpense);

export default router;
