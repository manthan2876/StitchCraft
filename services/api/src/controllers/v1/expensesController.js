import { getClient, getShop } from './_common.js';
import { isPositivePaise } from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

export const listExpenses = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const limit = Math.min(Math.max(Number(req.query.limit) || 100, 1), 500);
  const from = typeof req.query.from === 'string' && req.query.from.trim() ? req.query.from.trim() : null;
  const to = typeof req.query.to === 'string' && req.query.to.trim() ? req.query.to.trim() : null;

  let query = client
    .from('expenses')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('spent_on', { ascending: false })
    .order('created_at', { ascending: false })
    .limit(limit);

  if (from) query = query.gte('spent_on', from);
  if (to) query = query.lte('spent_on', to);

  const { data, error } = await query;
  if (error) throw error;

  return res.json({ data: { expenses: data || [] }, requestId: req.requestId });
};

export const createExpense = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  const title = String(body.title || body.description || '').trim();
  const amountPaise = Number(body.amountPaise ?? body.amount_paise);

  if (!title) {
    return sendJsonError(res, 400, 'INVALID_TITLE', 'Expense title is required', { requestId: req.requestId });
  }
  if (!isPositivePaise(amountPaise)) {
    return sendJsonError(res, 400, 'INVALID_AMOUNT', 'amountPaise must be a positive integer', { requestId: req.requestId });
  }

  const { data, error } = await client
    .from('expenses')
    .insert({
      ...(body.id ? { id: body.id } : {}),
      shop_id: shop.id,
      title,
      category: String(body.category || 'general').trim() || 'general',
      amount_paise: amountPaise,
      spent_on: body.spentOn || body.spent_on || new Date().toISOString().slice(0, 10),
      payment_method: body.paymentMethod || body.payment_method || 'cash',
      notes: body.notes || null,
    })
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { expense: data }, requestId: req.requestId });
};

export const updateExpense = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id } = req.params;
  const body = req.body || {};

  const update = {};
  if (body.title !== undefined || body.description !== undefined) {
    const title = String(body.title ?? body.description).trim();
    if (!title) {
      return sendJsonError(res, 400, 'INVALID_TITLE', 'Expense title cannot be empty', { requestId: req.requestId });
    }
    update.title = title;
  }
  if (body.category !== undefined) update.category = String(body.category).trim() || 'general';
  if (body.amountPaise !== undefined || body.amount_paise !== undefined) {
    const amt = Number(body.amountPaise ?? body.amount_paise);
    if (!isPositivePaise(amt)) {
      return sendJsonError(res, 400, 'INVALID_AMOUNT', 'amountPaise must be a positive integer', { requestId: req.requestId });
    }
    update.amount_paise = amt;
  }
  if (body.spentOn !== undefined || body.spent_on !== undefined) update.spent_on = body.spentOn ?? body.spent_on;
  if (body.paymentMethod !== undefined || body.payment_method !== undefined) {
    update.payment_method = body.paymentMethod ?? body.payment_method;
  }
  if (body.notes !== undefined) update.notes = body.notes;
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable expense fields provided', { requestId: req.requestId });
  }

  let query = client
    .from('expenses')
    .update(update)
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);
  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data, error } = await query.select().maybeSingle();
  if (error) throw error;
  if (!data) {
    return sendJsonError(res, 404, 'EXPENSE_NOT_FOUND', 'Expense not found or version mismatch', { requestId: req.requestId });
  }

  return res.json({ data: { expense: data }, requestId: req.requestId });
};

export const deleteExpense = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id } = req.params;

  const { data, error } = await client
    .from('expenses')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return sendJsonError(res, 404, 'EXPENSE_NOT_FOUND', 'Expense not found', { requestId: req.requestId });
  }

  return res.json({ data: { expense: data, deleted: true }, requestId: req.requestId });
};

export default { listExpenses, createExpense, updateExpense, deleteExpense };
