import { randomUUID } from 'node:crypto';
import { createPerUserClient } from '../../config/supabase.js';
import {
  isPositivePaise,
  isValidPaymentKind,
  isValidPaymentMethod,
  isUuid,
  requiredFields,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';
import { formatOrderNo } from '../../utils/identifiers.js';
import { getShop } from './_common.js';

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
  if (!isValidPaymentKind(body.kind)) {
    return sendJsonError(res, 400, 'INVALID_KIND', "kind must be 'payment' or 'refund'", { requestId: req.requestId });
  }
  if (!isPositivePaise(body.amountPaise)) {
    return sendJsonError(res, 400, 'INVALID_AMOUNT', 'amountPaise must be a positive integer', { requestId: req.requestId });
  }
  const method = body.method || 'cash';
  if (!isValidPaymentMethod(method)) {
    return sendJsonError(res, 400, 'INVALID_METHOD', 'Invalid payment method', { requestId: req.requestId });
  }

  const paymentId = body.id ? String(body.id) : randomUUID();
  if (!isUuid(paymentId)) {
    return sendJsonError(res, 400, 'INVALID_ID', 'id must be a valid UUID', { requestId: req.requestId });
  }

  const { data: payment, error } = await client.rpc('add_payment', {
    p_id: paymentId,
    p_order_id: orderId,
    p_kind: body.kind,
    p_amount_paise: Number(body.amountPaise),
    p_method: method,
    p_paid_at: body.paidAt ?? body.paid_at ?? null,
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
      return sendJsonError(res, 409, 'OVERPAYMENT', 'Payment exceeds the order total', { requestId: req.requestId });
    }
    if (msg.includes('ORDER_CANCELLED')) {
      return sendJsonError(res, 409, 'ORDER_CANCELLED', 'Cannot add payment to a cancelled order', { requestId: req.requestId });
    }
    if (msg.includes('IDEMPOTENCY_MISMATCH')) {
      return sendJsonError(res, 409, 'IDEMPOTENCY_MISMATCH', 'Payment id was already used with different values', { requestId: req.requestId });
    }
    throw apiError('PAYMENT_CREATE_FAILED', msg, { status: 400 });
  }

  const { data: balance } = await client.from('order_balances').select('*').eq('order_id', orderId).maybeSingle();
  return res.status(201).json({
    data: {
      payment,
      balancePaise: Number(balance?.balance_paise ?? 0),
    },
    requestId: req.requestId,
  });
};

export const listPayments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id: orderId } = req.params;
  const shop = await getShop(client);

  const { data, error } = await client
    .from('payments')
    .select('*')
    .eq('order_id', orderId)
    .eq('shop_id', shop.id)
    .order('paid_at', { ascending: false });
  if (error) throw apiError('PAYMENTS_LIST_FAILED', error.message, { status: 500 });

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
    .select('*')
    .eq('shop_id', shop.id)
    .order('paid_at', { ascending: false })
    .limit(limit);
  if (from) paymentsQuery = paymentsQuery.gte('paid_at', from);

  const [{ data: payments, error: paymentsError }, { data: allOrders, error: ordersError }] = await Promise.all([
    paymentsQuery,
    client
      .from('orders')
      .select('id,order_no,deleted_at,cancelled_at,cancel_resolution')
      .eq('shop_id', shop.id),
  ]);
  if (paymentsError) throw apiError('PAYMENTS_LIST_FAILED', paymentsError.message, { status: 500 });
  if (ordersError) throw apiError('ORDERS_LOOKUP_FAILED', ordersError.message, { status: 500 });

  const orderMap = new Map((allOrders || []).map((o) => [o.id, o]));
  const annotated = (payments || []).map((p) => {
    const order = orderMap.get(p.order_id);
    return {
      ...p,
      order_no: order?.order_no ?? null,
      order_code: order ? formatOrderNo(order.order_no) : null,
      order_deleted: Boolean(order?.deleted_at),
      order_cancelled: Boolean(order?.cancelled_at),
      cancel_resolution: order?.cancel_resolution || null,
    };
  });

  return res.json({ data: { payments: annotated }, requestId: req.requestId });
};

export default { recordPayment, listPayments, listShopPayments };
