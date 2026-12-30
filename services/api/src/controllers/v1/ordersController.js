import { createPerUserClient, supabase as supabaseAdmin } from '../../config/supabase.js';
import {
  isNonNegativePaise,
  isPositivePaise,
  requiredFields,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';
import { calculateOrderTotalPaise, todayIsoInIst } from '../../utils/dateAndTotals.js';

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

  let query = client.from('orders').select('*').is('deleted_at', null).order('seq', { ascending: false }).limit(pageSize);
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
  const idempotencyKey = req.get('Idempotency-Key') || body.idempotencyKey || null;

  const hasCustomerId = Boolean(body.customerId);
  const hasNewCustomer = body.newCustomer && typeof body.newCustomer === 'object' && String(body.newCustomer.name || '').trim().length >= 2;
  if (!hasCustomerId && !hasNewCustomer) {
    return sendJsonError(res, 400, 'MISSING_CUSTOMER', 'customerId or newCustomer.name (>= 2 chars) is required', { requestId: req.requestId });
  }
  if (!isNonNegativePaise(body.advancePaise ?? 0)) {
    return sendJsonError(res, 400, 'INVALID_ADVANCE', 'advancePaise must be a non-negative integer', { requestId: req.requestId });
  }

  const garments = Array.isArray(body.garments) ? body.garments : [];
  if (garments.length === 0) {
    return sendJsonError(res, 400, 'GARMENTS_REQUIRED', 'An order must contain at least one garment', { requestId: req.requestId });
  }
  for (const g of garments) {
    if (g.tagNo !== undefined && g.tagNo !== null && (!Number.isInteger(Number(g.tagNo)) || Number(g.tagNo) <= 0)) {
      return sendJsonError(res, 400, 'INVALID_TAG_NO', 'tagNo must be a positive integer when provided', { requestId: req.requestId });
    }
    if (!isNonNegativePaise(g.pricePaise ?? 0) || !isNonNegativePaise(g.liningPaise ?? 0)) {
      return sendJsonError(res, 400, 'INVALID_PRICE', 'pricePaise and liningPaise must be non-negative integers', { requestId: req.requestId });
    }
  }

  const computedTotal = calculateOrderTotalPaise(garments);
  if (Number(body.advancePaise || 0) > computedTotal && computedTotal > 0) {
    return sendJsonError(res, 400, 'ADVANCE_EXCEEDS_TOTAL', 'advance cannot exceed order total', { requestId: req.requestId });
  }

  // Optional strict guard preventing half-created orders when Maap photo/measurement is required.
  const hasMeasurements =
    body.measurementsSnapshot &&
    typeof body.measurementsSnapshot === 'object' &&
    Object.keys(body.measurementsSnapshot).length > 0;
  const hasPhoto = Array.isArray(body.photos) && body.photos.length > 0;
  if (body.requireMaapPhoto === true && body.allowMissingMaapPhoto !== true && !hasMeasurements && !hasPhoto) {
    return sendJsonError(
      res,
      400,
      'MAAP_PHOTO_REQUIRED',
      'Order requires measurements or a Maap photo (or pass allowMissingMaapPhoto=true)',
      { requestId: req.requestId },
    );
  }

  const shop = await getShop(client);
  const today = todayIsoInIst();
  const rpcPayload = {
    p_shop_id: shop.id,
    p_order_id: body.id || null,
    p_customer_id: body.customerId || null,
    p_new_customer: hasNewCustomer ? body.newCustomer : null,
    p_ordered_on: today,
    p_notes: body.notes || null,
    p_garments: garments.map((g) => ({
      id: g.id || null,
      tagNo: body.tagNo !== undefined && body.tagNo !== null
        ? Number(body.tagNo)
        : (g.tagNo !== undefined && g.tagNo !== null ? Number(g.tagNo) : null),
      type: g.type || g.garmentType || 'blouse',
      dueDate: g.dueDate || today,
      status: g.status || 'pending',
      urgent: g.urgent === true,
      pricePaise: Number(g.pricePaise || 0),
      liningPaise: Number(g.liningPaise || 0),
      hasSample: g.hasSample === true,
      notes: g.notes !== undefined && g.notes !== null ? String(g.notes).trim() || null : null,
    })),
    p_advance_paise: Number(body.advancePaise || 0),
    p_advance_method: body.method || 'cash',
    p_idempotency_key: idempotencyKey,
    p_measurements_snapshot:
      body.measurementsSnapshot && typeof body.measurementsSnapshot === 'object' && !Array.isArray(body.measurementsSnapshot)
        ? body.measurementsSnapshot
        : null,
    p_order_number: body.orderNumber ? String(body.orderNumber).trim() : null,
  };

  const { data, error } = await client.rpc('create_order_atomic', rpcPayload);
  if (error) {
    const code = /ADVANCE_EXCEEDS_TOTAL|GARMENTS_REQUIRED|INVALID_/.test(error.message || '') ? 400 : 409;
    throw apiError('ORDER_CREATE_FAILED', error.message, code);
  }

  return res.status(201).json({
    data: {
      order: data?.order,
      garments: data?.garments || [],
      payment: data?.payment || null,
      balancePaise: Number(data?.balancePaise ?? 0),
    },
    requestId: req.requestId,
  });
};

export const getOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const [orderResult, paymentsResult, garmentsResult, shareLinkResult] = await Promise.all([
    client.from('orders').select('*').eq('id', id).eq('shop_id', shop.id).is('deleted_at', null).maybeSingle(),
    client.from('payments').select('*').eq('order_id', id).eq('shop_id', shop.id).order('paid_at', { ascending: false }),
    client.from('garments').select('*').eq('order_id', id).eq('shop_id', shop.id).is('deleted_at', null).order('seq', { ascending: true }),
    client
      .from('share_links')
      .select('id,expires_at,revoked_at,created_at')
      .eq('order_id', id)
      .eq('shop_id', shop.id)
      .is('revoked_at', null)
      .gt('expires_at', new Date().toISOString())
      .order('created_at', { ascending: false })
      .limit(1)
      .maybeSingle(),
  ]);
  if (orderResult.error) throw orderResult.error;
  if (!orderResult.data) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or belongs to another shop', { requestId: req.requestId });
  }
  if (paymentsResult.error) throw paymentsResult.error;
  if (garmentsResult.error) throw garmentsResult.error;
  const hasActiveShareLink = Boolean(!shareLinkResult.error && shareLinkResult.data);

  const garmentIds = (garmentsResult.data || []).map((g) => g.id);
  let photos = [];
  if (garmentIds.length > 0) {
    const photosResult = await client
      .from('garment_photos')
      .select('id,garment_id,kind,storage_path,created_at')
      .eq('shop_id', shop.id)
      .in('garment_id', garmentIds)
      .is('deleted_at', null)
      .order('created_at', { ascending: false });
    if (!photosResult.error && photosResult.data?.length) {
      const bucket = process.env.PHOTO_UPLOAD_BUCKET || 'maap-images';
      photos = await Promise.all(
        photosResult.data.map(async (photo) => {
          const { data: signed, error: signErr } = await supabaseAdmin.storage
            .from(bucket)
            .createSignedUrl(photo.storage_path, 900);
          return { ...photo, signedUrl: signErr ? null : (signed?.signedUrl || null) };
        }),
      );
    }
  }

  const paid = (paymentsResult.data || []).reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -Number(p.amount_paise || 0) : Number(p.amount_paise || 0)),
    0,
  );
  return res.json({
    data: {
      order: orderResult.data,
      garments: garmentsResult.data || [],
      payments: paymentsResult.data || [],
      photos,
      hasActiveShareLink,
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
  // total_paise is strictly server-derived from garment line items; ignore/reject client overrides.
  if (body.notes !== undefined) update.notes = body.notes;
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable fields provided (totalPaise is server-derived)', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const updated = await client
    .from('orders')
    .update(update)
    .eq('id', id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .is('deleted_at', null)
    .select()
    .single();
  if (updated.error) throw apiError('ORDER_UPDATE_FAILED', updated.message, 409, { requestId: req.requestId });
  if (!updated.data) {
    return sendJsonError(res, 409, 'VERSION_CONFLICT', 'Order was modified by another device', { requestId: req.requestId });
  }
  return res.json({ data: { order: updated.data }, requestId: req.requestId });
};

export const cancelOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  if (body.version !== undefined && !Number.isInteger(body.version)) {
    return sendJsonError(res, 400, 'INVALID_VERSION', 'version must be an integer', { requestId: req.requestId });
  }

  const shop = await getShop(client);

  // Check if any money was already collected so cancellation never silently hides an advance.
  const { data: existingPayments, error: payLookupError } = await client
    .from('payments')
    .select('kind,amount_paise')
    .eq('order_id', id)
    .eq('shop_id', shop.id);
  if (payLookupError) throw apiError('PAYMENTS_LOOKUP_FAILED', payLookupError.message, 500);

  const paidPaise = (existingPayments || []).reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -Number(p.amount_paise || 0) : Number(p.amount_paise || 0)),
    0,
  );
  const resolution = body.cancelResolution || body.resolution || null;
  if (paidPaise > 0 && !['refund', 'forfeit', 'credit'].includes(resolution)) {
    return sendJsonError(
      res,
      400,
      'CANCEL_RESOLUTION_REQUIRED',
      'Order has received payments; specify cancelResolution as refund, forfeit, or credit',
      { requestId: req.requestId },
    );
  }

  const now = new Date().toISOString();
  let query = client
    .from('orders')
    .update({
      cancelled_at: now,
      cancel_resolution: resolution,
      cancel_note: body.cancelNote || body.note || null,
    })
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);
  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data: order, error } = await query.select().single();
  if (error || !order) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or version mismatch', { requestId: req.requestId });
  }

  let refundPayment = null;
  if (paidPaise > 0 && resolution === 'refund') {
    const { data: refundData, error: refundError } = await client.rpc('record_payment_atomic', {
      p_shop_id: shop.id,
      p_order_id: id,
      p_kind: 'refund',
      p_amount_paise: paidPaise,
      p_method: body.refundMethod || 'cash',
      p_idempotency_key: `cancel-refund-${id}`,
    });
    if (refundError) throw apiError('REFUND_FAILED', refundError.message, 409);
    refundPayment = refundData?.payment || null;
  }

  const { error: garmentError } = await client
    .from('garments')
    .update({ status: 'cancelled' })
    .eq('order_id', id)
    .eq('shop_id', shop.id)
    .in('status', ['pending', 'stitching', 'ready'])
    .is('deleted_at', null);
  if (garmentError) throw apiError('GARMENT_CANCEL_FAILED', garmentError.message, 500);

  return res.json({ data: { order, cancelled: true, cancelResolution: resolution, refundPayment }, requestId: req.requestId });
};

export const deleteOrder = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  if (body.version !== undefined && !Number.isInteger(body.version)) {
    return sendJsonError(res, 400, 'INVALID_VERSION', 'version must be an integer', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const now = new Date().toISOString();
  let query = client
    .from('orders')
    .update({ deleted_at: now })
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);
  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data: order, error } = await query.select().single();
  if (error || !order) {
    return sendJsonError(res, 404, 'ORDER_NOT_FOUND', 'Order not found or version mismatch', { requestId: req.requestId });
  }

  const { error: garmentError } = await client
    .from('garments')
    .update({ deleted_at: now })
    .eq('order_id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);
  if (garmentError) throw apiError('GARMENT_DELETE_FAILED', garmentError.message, 500);

  return res.json({ data: { order, deleted: true }, requestId: req.requestId });
};

export default { listOrders, createOrder, getOrder, patchOrder, cancelOrder, deleteOrder };
