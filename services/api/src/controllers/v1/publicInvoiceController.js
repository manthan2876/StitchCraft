import crypto from 'node:crypto';
import { supabase as supabaseAdmin } from '../../config/supabase.js';
import { formatOrderNo } from '../../utils/identifiers.js';

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');

export const getPublicInvoice = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, private');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');

  const token = String(req.params.token || '');
  if (!/^[A-Za-z0-9_-]{24,128}$/.test(token)) {
    return res.status(400).json({ error: { code: 'INVALID_TOKEN', message: 'Invalid invoice token', details: [], requestId: req.requestId } });
  }

  const { data: order, error: orderError } = await supabaseAdmin
    .from('orders')
    .select('id,shop_id,customer_id,order_no,ordered_on,notes,cancelled_at,cancel_resolution,share_expires_at')
    .eq('share_token_hash', sha256(token))
    .is('deleted_at', null)
    .maybeSingle();
  if (orderError) throw orderError;

  if (!order || (order.share_expires_at && new Date(order.share_expires_at).getTime() <= Date.now())) {
    return res.status(410).json({ error: { code: 'INVOICE_UNAVAILABLE', message: 'This invoice link is expired or revoked', details: [], requestId: req.requestId } });
  }

  const [
    { data: shop, error: shopError },
    { data: customer, error: customerError },
    { data: garments, error: garmentsError },
    { data: payments, error: paymentsError },
    { data: balance, error: balanceError },
  ] = await Promise.all([
    supabaseAdmin.from('shops').select('id,name,phone,address,upi_id,logo_path').eq('id', order.shop_id).maybeSingle(),
    supabaseAdmin.from('customers').select('name').eq('id', order.customer_id).eq('shop_id', order.shop_id).maybeSingle(),
    supabaseAdmin
      .from('garments')
      .select('id,type_name,due_date,status,urgent,price_paise,lining_paise,alteration_count,sample_returned_at,delivered_at')
      .eq('shop_id', order.shop_id)
      .eq('order_id', order.id)
      .is('deleted_at', null)
      .order('created_at', { ascending: true }),
    supabaseAdmin
      .from('payments')
      .select('id,kind,amount_paise,method,paid_at')
      .eq('shop_id', order.shop_id)
      .eq('order_id', order.id)
      .order('paid_at', { ascending: true }),
    supabaseAdmin
      .from('order_balances')
      .select('total_paise,paid_paise,balance_paise')
      .eq('shop_id', order.shop_id)
      .eq('order_id', order.id)
      .maybeSingle(),
  ]);

  if (shopError) throw shopError;
  if (customerError) throw customerError;
  if (garmentsError) throw garmentsError;
  if (paymentsError) throw paymentsError;
  if (balanceError) throw balanceError;

  const refunded = (payments || []).filter((p) => p.kind === 'refund').reduce((sum, p) => sum + Number(p.amount_paise), 0);

  return res.json({
    data: {
      invoiceNumber: formatOrderNo(order.order_no),
      orderNo: order.order_no,
      issuedOn: order.ordered_on,
      currency: 'INR',
      cancelledAt: order.cancelled_at,
      cancelResolution: order.cancel_resolution,
      customer: { name: customer?.name || 'Customer' },
      shop: {
        id: order.shop_id,
        shopName: shop?.name || null,
        phone: shop?.phone || null,
        address: shop?.address || null,
        upiId: shop?.upi_id || null,
      },
      items: (garments || []).map((g) => ({
        id: g.id,
        typeName: g.type_name,
        dueDate: g.due_date,
        status: g.status,
        urgent: Boolean(g.urgent),
        pricePaise: Number(g.price_paise || 0),
        liningPaise: Number(g.lining_paise || 0),
        alterationCount: Number(g.alteration_count || 0),
        sampleReturnedAt: g.sample_returned_at,
        deliveredAt: g.delivered_at,
      })),
      payments: (payments || []).map((p) => ({
        id: p.id,
        kind: p.kind,
        amountPaise: Number(p.amount_paise),
        method: p.method,
        paidAt: p.paid_at,
      })),
      totalPaise: Number(balance?.total_paise ?? 0),
      paidPaise: Number(balance?.paid_paise ?? 0),
      refundedPaise: refunded,
      balancePaise: Number(balance?.balance_paise ?? 0),
      notes: order.notes,
    },
    requestId: req.requestId,
  });
};

export default { getPublicInvoice };
