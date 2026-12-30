import { randomUUID } from 'node:crypto';
import { createPerUserClient } from '../../config/supabase.js';
import {
  isNonNegativePaise,
  isValidCancelResolution,
  isValidPaymentMethod,
  isUuid,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';
import { todayIsoInIst } from '../../utils/dateAndTotals.js';
import { formatOrderNo } from '../../utils/identifiers.js';
import { getShop, sendStale } from './_common.js';

const decorateOrder = (order, balance = null) => ({
  ...order,
  order_code: formatOrderNo(order.order_no),
  total_paise: Number(balance?.total_paise ?? 0),
  paid_paise: Number(balance?.paid_paise ?? 0),
  balance_paise: Number(balance?.balance_paise ?? 0),
});

export const listOrders = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { customerId, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);
  const shop = await getShop(client);

  let query = client
    .from('orders')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('seq', { ascending: false })
    .limit(pageSize);

  if (customerId) query = query.eq('customer_id', customerId);
  if (cursor) query = query.lte('seq', Number(cursor));

  const { data: rows, error } = await query;
  if (error) throw apiError('ORDERS_LIST_FAILED', error.message, { status: 500 });

  const orderIds = (rows || []).map((o) => o.id);
  let balanceMap = new Map();
  if (orderIds.length > 0) {
    const { data: balances, error: balError } = await client
      .from('order_balances')
      .select('*')
      .eq('shop_id', shop.id)
      .in('order_id', orderIds);
    if (balError) throw apiError('BALANCES_LOOKUP_FAILED', balError.message, { status: 500 });
    balanceMap = new Map((balances || []).map((b) => [b.order_id, b]));
  }

  const orders = (rows || []).map((o) => decorateOrder(o, balanceMap.get(o.id)));
  return res.json({
    data: {
      orders,
      nextCursor: orders.length > 0 ? orders[orders.length - 1].seq : null,
      hasMore: orders.length === pageSize,
    },
    requestId: req.requestId,
  });
};

export const createOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const body = req.body || {};
  const orderId = body.id ? String(body.id) : randomUUID();
  if (!isUuid(orderId)) {
    return sendJsonError(res, 400, 'INVALID_ID', 'id must be a valid UUID', { requestId: req.requestId });
  }

  const customerId = body.customerId || body.customer_id;
  if (!customerId || !isUuid(customerId)) {
    return sendJsonError(res, 400, 'MISSING_CUSTOMER', 'Valid customerId UUID is required', { requestId: req.requestId });
  }

  const garments = Array.isArray(body.garments) ? body.garments : [];
  if (garments.length === 0) {
    return sendJsonError(res, 400, 'GARMENTS_REQUIRED', 'An order must contain at least one garment', { requestId: req.requestId });
  }

  const advancePaise = Number(body.advancePaise ?? body.advance_paise ?? 0);
  if (!isNonNegativePaise(advancePaise)) {
    return sendJsonError(res, 400, 'INVALID_ADVANCE', 'advancePaise must be a non-negative integer', { requestId: req.requestId });
  }

  const method = body.method || 'cash';
  if (!isValidPaymentMethod(method)) {
    return sendJsonError(res, 400, 'INVALID_METHOD', 'Invalid payment method', { requestId: req.requestId });
  }

  const advanceId = body.advanceId || body.advance_id || (advancePaise > 0 ? randomUUID() : null);
  const today = todayIsoInIst();

  const normalizedGarments = garments.map((g) => ({
    type_name: String(g.typeName ?? g.type_name ?? g.garmentType ?? g.type ?? 'Blouse').trim() || 'Blouse',
    due_date: g.dueDate ?? g.due_date ?? today,
    price_paise: Math.max(0, Number(g.pricePaise ?? g.price_paise ?? 0)),
    lining_paise: Math.max(0, Number(g.liningPaise ?? g.lining_paise ?? 0)),
    garment_type_id: g.garmentTypeId ?? g.garment_type_id ?? null,
    measurements: g.measurements && typeof g.measurements === 'object' ? g.measurements : null,
    urgent: Boolean(g.urgent),
    notes: g.notes ? String(g.notes).trim() : null,
  }));

  const { data: order, error } = await client.rpc('create_order', {
    p_order_id: orderId,
    p_customer_id: customerId,
    p_garments: normalizedGarments,
    p_notes: body.notes ?? null,
    p_ordered_on: body.orderedOn ?? body.ordered_on ?? today,
    p_advance_paise: advancePaise,
    p_advance_id: advanceId,
    p_method: method,
  });

  if (error) {
    const status = /NOT_FOUND/.test(error.message || '') ? 404 : /OVERPAYMENT|GARMENTS_REQUIRED/.test(error.message || '') ? 400 : 409;
    return sendJsonError(res, status, error.code || 'ORDER_CREATE_FAILED', error.message, { requestId: req.requestId });
  }

  const [garmentsRes, paymentsRes, balanceRes] = await Promise.all([
    client.from('garments').select('*').eq('order_id', order.id).is('deleted_at', null).order('created_at', { ascending: true }),
    client.from('payments').select('*').eq('order_id', order.id).order('paid_at', { ascending: false }),
    client.from('order_balances').select('*').eq('order_id', order.id).maybeSingle(),
  ]);

  return res.status(201).json({
    data: {
      order: decorateOrder(order, balanceRes.data),
      garments: garmentsRes.data || [],
      payments: paymentsRes.data || [],
      balancePaise: Number(balanceRes.data?.balance_paise ?? 0),
    },
    requestId: req.requestId,
  });
};

export const getOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const [orderResult, garmentsResult, paymentsResult, balanceResult] = await Promise.all([
    client.from('orders').select('*').eq('id', id).eq('shop_id', shop.id).is('deleted_at', null).maybeSingle(),
    client.from('garments').select('*').eq('order_id', id).eq('shop_id', shop.id).is('deleted_at', null).order('created_at', { ascending: true }),
    client.from('payments').select('*').eq('order_id', id).eq('shop_id', shop.id).order('paid_at', { ascending: false }),
    client.from('order_balances').select('*').eq('order_id', id).eq('shop_id', shop.id).maybeSingle(),
  ]);

  if (orderResult.error) throw orderResult.error;
  if (!orderResult.data) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
  }
  if (garmentsResult.error) throw garmentsResult.error;
  if (paymentsResult.error) throw paymentsResult.error;
  if (balanceResult.error) throw balanceResult.error;

  const order = decorateOrder(orderResult.data, balanceResult.data);
  const hasActiveShareLink = Boolean(
    order.share_token_hash &&
    (!order.share_expires_at || new Date(order.share_expires_at).getTime() > Date.now()),
  );

  return res.json({
    data: {
      order,
      garments: garmentsResult.data || [],
      payments: paymentsResult.data || [],
      hasActiveShareLink,
      balancePaise: Number(balanceResult.data?.balance_paise ?? 0),
    },
    requestId: req.requestId,
  });
};

export const patchOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  const shop = await getShop(client);

  const baseVersion = body.baseVersion ?? body.base_version ?? body.version;
  if (!Number.isInteger(baseVersion)) {
    return sendJsonError(res, 400, 'MISSING_VERSION', 'version is required for order edits', { requestId: req.requestId });
  }

  const { data: current, error: lookupError } = await client
    .from('orders')
    .select('*')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (lookupError) throw lookupError;
  if (!current) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found', { requestId: req.requestId });
  }

  if (current.version !== baseVersion) {
    return sendStale(res, req, 'STALE_VERSION', 'This order changed, please review', current);
  }

  const update = {};
  if (body.notes !== undefined) update.notes = body.notes ?? null;
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable fields provided', { requestId: req.requestId });
  }

  const { data: updated, error } = await client
    .from('orders')
    .update(update)
    .eq('id', id)
    .eq('shop_id', shop.id)
    .eq('version', baseVersion)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!updated) {
    const { data: latest } = await client.from('orders').select('*').eq('id', id).eq('shop_id', shop.id).maybeSingle();
    return sendStale(res, req, 'STALE_VERSION', 'This order changed, please review', latest);
  }

  const { data: balance } = await client.from('order_balances').select('*').eq('order_id', id).maybeSingle();
  return res.json({ data: { order: decorateOrder(updated, balance) }, requestId: req.requestId });
};

export const cancelOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  const resolution = body.cancelResolution ?? body.cancel_resolution ?? body.resolution;

  if (!isValidCancelResolution(resolution)) {
    return sendJsonError(
      res,
      400,
      'RESOLUTION_REQUIRED',
      "cancelResolution must be 'refund' or 'forfeit'",
      { requestId: req.requestId },
    );
  }

  const { data: order, error } = await client.rpc('cancel_order', {
    p_order_id: id,
    p_resolution: resolution,
  });

  if (error) {
    const status = /NOT_FOUND/.test(error.message || '') ? 404 : 400;
    return sendJsonError(res, status, error.code || 'CANCEL_FAILED', error.message, { requestId: req.requestId });
  }

  const { data: balance } = await client.from('order_balances').select('*').eq('order_id', id).maybeSingle();
  return res.json({
    data: {
      order: decorateOrder(order, balance),
      cancelled: true,
      cancelResolution: resolution,
    },
    requestId: req.requestId,
  });
};

export const deleteOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;

  const { error } = await client.rpc('delete_order', { p_order_id: id });
  if (error) {
    const msg = error.message || 'Delete failed';
    if (msg.includes('ORDER_HAS_MONEY')) {
      return sendJsonError(res, 409, 'ORDER_HAS_MONEY', 'Refund received money first, or cancel this order instead', { requestId: req.requestId });
    }
    return sendJsonError(res, 400, error.code || 'ORDER_DELETE_FAILED', msg, { requestId: req.requestId });
  }

  return res.json({ data: { deleted: true, id }, requestId: req.requestId });
};

export default { listOrders, createOrder, getOrder, patchOrder, cancelOrder, deleteOrder };
