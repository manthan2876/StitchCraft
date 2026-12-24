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
  const order = await client.from('orders').select('id,total_paise').eq('id', orderId).eq('shop_id', shop.id).maybeSingle();
  if (order.error) throw order.error;
  if (!order.data) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
  }

  const paidResult = await client.from('payments').select('amount_paise,kind').eq('order_id', orderId).eq('shop_id', shop.id);
  if (paidResult.error) throw paidResult.error;
  const paid = (paidResult.data || []).reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -Number(p.amount_paise || 0) : Number(p.amount_paise || 0)),
    0,
  );
  const total = Number(order.data.total_paise);
  const newPaid = paid + Number(body.amountPaise);
  if (body.kind === 'refund') {
    if (Number(body.amountPaise) > paid) {
      return sendJsonError(res, 409, 'REFUND_EXCEEDS_PAID', 'Refund exceeds the amount already paid', { requestId: req.requestId });
    }
  } else if (newPaid > total) {
    return sendJsonError(res, 409, 'OVERPAYMENT', 'Payment exceeds the order balance', { requestId: req.requestId });
  }

  const created = await client
    .from('payments')
    .insert({
      shop_id: shop.id,
      order_id: orderId,
      kind: body.kind,
      amount_paise: Number(body.amountPaise),
      method: body.method || null,
      paid_at: new Date().toISOString(),
    })
    .select()
    .single();
  if (created.error) throw apiError('PAYMENT_CREATE_FAILED', created.error.message, 400);

  return res.status(201).json({ data: { payment: created.data, balancePaise: Math.max(0, total - newPaid) }, requestId: req.requestId });
};

export const listPayments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id: orderId } = req.params;
  const shop = await getShop(client);
  const order = await client.from('orders').select('id').eq('id', orderId).eq('shop_id', shop.id).maybeSingle();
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

export default { recordPayment, listPayments };
