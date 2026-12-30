import { createPerUserClient } from '../../config/supabase.js';
import { isPositivePaise, requiredFields, apiError } from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw apiError('SHOP_LOOKUP_FAILED', error.message, 500);
  const shop = data?.[0];
  if (!shop) throw apiError('SHOP_NOT_FOUND', 'No shop is associated with this account', 404);
  return shop;
};

export const recordPayment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id: orderId } = req.params;
  const body = req.body || {};
  const missing = requiredFields(body, ['kind', 'amountPaise']);
  if (missing.length > 0) {
    return sendJsonError(res, 400, 'MISSING_FIELDS', 'Missing payment fields', {
      details: missing.map((f) => ({ field: f })),
      requestId: req.requestId,
    });
  }
  if (!['advance', 'payment', 'refund'].includes(body.kind)) {
    return sendJsonError(res, 400, 'INVALID_KIND', "kind must be 'advance', 'payment', or 'refund'", { requestId: req.requestId });
  }
  if (!isPositivePaise(body.amountPaise)) {
    return sendJsonError(res, 400, 'INVALID_AMOUNT', 'amountPaise must be a positive integer', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const idempotencyKey = req.get('Idempotency-Key') || body.idempotencyKey || null;
  const { data, error } = await client.rpc('record_payment_atomic', {
    p_shop_id: shop.id,
    p_order_id: orderId,
    p_kind: body.kind,
    p_amount_paise: Number(body.amountPaise),
    p_method: body.method || null,
    p_idempotency_key: idempotencyKey,
  });
  if (error) {
    const msg = error.message || 'Payment failed';
    if (msg.includes('ORDER_NOT_FOUND')) {
      return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
    }
    if (msg.includes('REFUND_EXCEEDS_PAID')) {
      return sendJsonError(res, 409, 'REFUND_EXCEEDS_PAID', 'Refund exceeds the amount already paid', { requestId: req.requestId });
    }
    if (msg.includes('OVERPAYMENT')) {
      return sendJsonError(res, 409, 'OVERPAYMENT', 'Payment exceeds the order balance', { requestId: req.requestId });
    }
    throw apiError('PAYMENT_CREATE_FAILED', msg, 400);
  }

  return res.status(data?.idempotentReplay ? 200 : 201).json({
    data: {
      payment: data?.payment,
      balancePaise: Number(data?.balancePaise ?? 0),
      idempotentReplay: Boolean(data?.idempotentReplay),
    },
    requestId: req.requestId,
  });
};

export const listPayments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id: orderId } = req.params;
  const shop = await getShop(client);
  const order = await client.from('orders').select('id').eq('id', orderId).eq('shop_id', shop.id).is('deleted_at', null).maybeSingle();
  if (order.error) throw order.error;
  if (!order.data) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
  }

  const { data, error } = await client
    .from('payments')
    .select('*')
    .eq('order_id', orderId)
    .eq('shop_id', shop.id)
    .order('paid_at', { ascending: false });
  if (error) throw apiError('PAYMENTS_LIST_FAILED', error.message, 500);

  return res.json({ data: { payments: data || [] }, requestId: req.requestId });
};

export const listShopPayments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const shop = await getShop(client);
  const limitRaw = Number(req.query.limit);
  const limit = Number.isFinite(limitRaw) && limitRaw > 0 ? Math.min(limitRaw, 1000) : 500;
  const from = typeof req.query.from === 'string' && req.query.from.trim() ? req.query.from.trim() : null;

  let paymentsQuery = client
    .from('payments')
    .select('id,order_id,kind,amount_paise,method,paid_at,created_at')
    .eq('shop_id', shop.id)
    .order('paid_at', { ascending: false })
    .limit(limit);

  if (from) {
    paymentsQuery = paymentsQuery.gte('paid_at', from);
  }

  const [{ data: payments, error: paymentsError }, { data: allOrders, error: ordersError }] = await Promise.all([
    paymentsQuery,
    client
      .from('orders')
      .select('id,deleted_at,cancelled_at,cancel_resolution,order_number')
      .eq('shop_id', shop.id),
  ]);

  if (paymentsError) throw apiError('PAYMENTS_LIST_FAILED', paymentsError.message, 500);
  if (ordersError) throw apiError('ORDERS_LOOKUP_FAILED', ordersError.message, 500);

  // Never hide received cash: keep payments from deleted/cancelled orders visible and annotate them.
  const orderMap = new Map((allOrders || []).map((o) => [o.id, o]));
  const annotatedPayments = (payments || []).map((p) => {
    const order = orderMap.get(p.order_id);
    return {
      ...p,
      order_number: order?.order_number || null,
      order_deleted: Boolean(order?.deleted_at),
      order_deleted_at: order?.deleted_at || null,
      order_cancelled: Boolean(order?.cancelled_at),
      order_cancelled_at: order?.cancelled_at || null,
      cancel_resolution: order?.cancel_resolution || null,
    };
  });

  return res.json({ data: { payments: annotatedPayments }, requestId: req.requestId });
};

export default { recordPayment, listPayments, listShopPayments };
