import crypto from 'node:crypto';
import { supabase as supabaseAdmin } from '../../config/supabase.js';

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');

export const getPublicInvoice = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, private');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');

  const token = String(req.params.token || '');
  if (!/^[A-Za-z0-9_-]{24,128}$/.test(token)) {
    return res.status(400).json({ error: { code: 'INVALID_TOKEN', message: 'Invalid invoice token', details: [], requestId: req.requestId } });
  }

  const { data: link, error: linkError } = await supabaseAdmin
    .from('share_links')
    .select('id,shop_id,order_id,expires_at,revoked_at')
    .eq('token_hash', sha256(token))
    .maybeSingle();
  if (linkError) throw linkError;
  if (!link || link.revoked_at || new Date(link.expires_at).getTime() <= Date.now()) {
    return res.status(410).json({ error: { code: 'INVOICE_UNAVAILABLE', message: 'This invoice link is expired or revoked', details: [], requestId: req.requestId } });
  }

  const { data: order, error: orderError } = await supabaseAdmin
    .from('orders')
    .select('id,shop_id,customer_id,ordered_on,total_paise,notes,cancelled_at')
    .eq('id', link.order_id)
    .eq('shop_id', link.shop_id)
    .is('deleted_at', null)
    .maybeSingle();
  if (orderError) throw orderError;
  if (!order) {
    return res.status(404).json({ error: { code: 'INVOICE_NOT_FOUND', message: 'Invoice not found', details: [], requestId: req.requestId } });
  }

  const [
    { data: shop, error: shopError },
    { data: customer, error: customerError },
    { data: garments, error: garmentsError },
    { data: payments, error: paymentsError },
  ] = await Promise.all([
    supabaseAdmin.from('shops').select('id,name,phone,address,upi_id').eq('id', order.shop_id).maybeSingle(),
    supabaseAdmin.from('customers').select('name').eq('id', order.customer_id).eq('shop_id', order.shop_id).maybeSingle(),
    supabaseAdmin.from('garments').select('id,tag_no,garment_type,due_date,status,urgent,price_paise,lining_paise,alteration_count,sample_returned_at,delivered_at').eq('shop_id', order.shop_id).eq('order_id', order.id).is('deleted_at', null).order('seq', { ascending: true }),
    supabaseAdmin.from('payments').select('id,kind,amount_paise,method,paid_at').eq('shop_id', order.shop_id).eq('order_id', order.id).order('seq', { ascending: true }),
  ]);

  if (shopError) throw shopError;
  if (customerError) throw customerError;
  if (garmentsError) throw garmentsError;
  if (paymentsError) throw paymentsError;

  const paid = (payments || []).filter((p) => p.kind !== 'refund').reduce((sum, p) => sum + Number(p.amount_paise), 0);
  const refunded = (payments || []).filter((p) => p.kind === 'refund').reduce((sum, p) => sum + Number(p.amount_paise), 0);
  const total = Number(order.total_paise || 0);

  return res.json({
    data: {
      invoiceNumber: String(order.id).slice(0, 8),
      issuedOn: order.ordered_on,
      currency: 'INR',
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
        tagNo: g.tag_no,
        type: g.garment_type,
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
      totalPaise: total,
      paidPaise: paid,
      refundedPaise: refunded,
      balancePaise: total - paid + refunded,
      notes: order.notes,
    },
    requestId: req.requestId,
  });
};

export default { getPublicInvoice };