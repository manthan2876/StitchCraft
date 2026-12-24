import { createPerUserClient } from '../../config/supabase.js';
import {
  isNonNegativePaise,
  isPositivePaise,
  requiredFields,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

const orderCreateMap = {
  customerId: 'customer_id',
  totalPaise: 'total_paise',
  notes: 'notes',
};
const orderUpdateMap = {
  customerId: 'customer_id',
  totalPaise: 'total_paise',
  notes: 'notes',
};

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw apiError('SHOP_LOOKUP_FAILED', error.message, 500);
  const shop = data?.[0];
  if (!shop) throw apiError('SHOP_NOT_FOUND', 'No shop is associated with this account', 404);
  return shop;
};

const mapOrder = (order) => order;

export const listOrders = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { customerId, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);

  let query = client.from('orders').select('*').order('seq', { ascending: false }).limit(pageSize);
  if (customerId) query = query.eq('customer_id', customerId);
  if (cursor) query = query.lte('seq', Number(cursor));

  const { data, error } = await query;
  if (error) throw apiError('ORDERS_LIST_FAILED', error.message, 500);

  const rows = data || [];
  return res.json({
    data: {
      orders: rows,
      nextCursor: rows.length > 0 ? rows[rows.length - 1].seq : null,
      hasMore: rows.length === pageSize,
    },
    requestId: req.requestId,
  });
};

export const createOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const body = req.body || {};
  const missing = requiredFields(body, ['customerId', 'totalPaise']);
  if (missing.length > 0) {
    return sendJsonError(res, 400, 'MISSING_FIELDS', 'Missing required order fields', {
      details: missing.map((f) => ({ field: f })),
      requestId: req.requestId,
    });
  }
  if (!isNonNegativePaise(body.totalPaise)) {
    return sendJsonError(res, 400, 'INVALID_TOTAL', 'totalPaise must be a non-negative integer', { requestId: req.requestId });
  }
  if (!isNonNegativePaise(body.advancePaise ?? 0)) {
    return sendJsonError(res, 400, 'INVALID_ADVANCE', 'advancePaise must be a non-negative integer', { requestId: req.requestId });
  }
  if (Number(body.advancePaise || 0) > Number(body.totalPaise || 0)) {
    return sendJsonError(res, 400, 'ADVANCE_EXCEEDS_TOTAL', 'advance cannot exceed order total', { requestId: req.requestId });
  }
  const garments = Array.isArray(body.garments) ? body.garments : [];
  if (garments.length === 0) {
    return sendJsonError(res, 400, 'GARMENTS_REQUIRED', 'An order must contain at least one garment', { requestId: req.requestId });
  }
  for (const g of garments) {
    if (!g.tagNo || !Number.isInteger(Number(g.tagNo)) || Number(g.tagNo) <= 0) {
      return sendJsonError(res, 400, 'INVALID_TAG_NO', 'Every garment needs a positive integer tagNo', { requestId: req.requestId });
    }
  }

  const shop = await getShop(client);
  const today = new Date().toISOString().slice(0, 10);
  const orderInsert = {
    shop_id: shop.id,
    customer_id: body.customerId,
    ordered_on: today,
    total_paise: Number(body.totalPaise),
    notes: body.notes || null,
  };
  const created = await client.from('orders').insert(orderInsert).select().single();
  if (created.error) throw apiError('ORDER_CREATE_FAILED', created.error.message, 400);
  const order = created.data;

  const garmentRows = garments.map((g) => ({
    shop_id: shop.id,
    order_id: order.id,
    tag_no: Number(g.tagNo),
    garment_type: g.type || 'blouse',
    due_date: g.dueDate || today,
    status: g.status || 'pending',
    urgent: g.urgent === true,
    price_paise: Number.isInteger(g.pricePaise) && g.pricePaise >= 0 ? g.pricePaise : 0,
    lining_paise: Number.isInteger(g.liningPaise) && g.liningPaise >= 0 ? g.liningPaise : 0,
    has_sample: g.hasSample === true,
  }));
  if (garmentRows.length > 0) {
    const inserted = await client.from('garments').insert(garmentRows).select();
    if (inserted.error) throw apiError('GARMENT_CREATE_FAILED', inserted.error.message, 400);
  }

  let balancePaise = Number(order.total_paise);
  if (Number(body.advancePaise || 0) > 0) {
    const payment = {
      shop_id: shop.id,
      order_id: order.id,
      kind: 'advance',
      amount_paise: Number(body.advancePaise),
      method: body.method || 'cash',
      paid_at: today,
    };
    const createdPayment = await client.from('payments').insert(payment).select().single();
    if (createdPayment.error) throw apiError('PAYMENT_CREATE_FAILED', createdPayment.error.message, 400);
    balancePaise -= Number(body.advancePaise);
  }

  return res.status(201).json({
    data: {
      order,
      garments: garmentRows,
      balancePaise: Math.max(0, balancePaise),
    },
    requestId: req.requestId,
  });
};

export const getOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const [orderResult, paymentsResult, garmentsResult] = await Promise.all([
    client.from('orders').select('*').eq('id', id).eq('shop_id', shop.id).maybeSingle(),
    client.from('payments').select('*').eq('order_id', id).eq('shop_id', shop.id).order('paid_at', { ascending: false }),
    client.from('garments').select('*').eq('order_id', id).eq('shop_id', shop.id).order('tag_no', { ascending: true }),
  ]);
  if (orderResult.error) throw orderResult.error;
  if (!orderResult.data) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
  }
  if (paymentsResult.error) throw paymentsResult.error;
  if (garmentsResult.error) throw garmentsResult.error;

  const paid = (paymentsResult.data || []).reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -Number(p.amount_paise || 0) : Number(p.amount_paise || 0)),
    0,
  );
  return res.json({
    data: {
      order: orderResult.data,
      garments: garmentsResult.data || [],
      payments: paymentsResult.data || [],
      balancePaise: Math.max(0, Number(orderResult.data.total_paise) - paid),
    },
    requestId: req.requestId,
  });
};

export const patchOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  if (!Number.isInteger(body.version)) {
    return sendJsonError(res, 400, 'MISSING_VERSION', 'version is required for optimistic concurrency', { requestId: req.requestId });
  }

  const update = {};
  if (body.customerId !== undefined) update.customer_id = body.customerId;
  if (body.totalPaise !== undefined) {
    if (!isNonNegativePaise(body.totalPaise)) {
      return sendJsonError(res, 400, 'INVALID_TOTAL', 'totalPaise must be a non-negative integer', { requestId: req.requestId });
    }
    update.total_paise = body.totalPaise;
  }
  if (body.notes !== undefined) update.notes = body.notes;
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable fields provided', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const updated = await client
    .from('orders')
    .update(update)
    .eq('id', id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .select()
    .single();
  if (updated.error) throw apiError('ORDER_UPDATE_FAILED', updated.message, 409, { requestId: req.requestId });
  if (!updated.data) {
    return sendJsonError(res, 409, 'VERSION_CONFLICT', 'Order was modified by another device', { requestId: req.requestId });
  }
  return res.json({ data: { order: updated.data }, requestId: req.requestId });
};

export default { listOrders, createOrder, getOrder, patchOrder };
