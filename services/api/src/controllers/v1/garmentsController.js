import { createPerUserClient } from '../../config/supabase.js';
import {
  STATUS_VALUES,
  isNonNegativePaise,
  isPositivePaise,
  isValidStatus,
  requiredFields,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw apiError('SHOP_LOOKUP_FAILED', error.message, 500);
  const shop = data?.[0];
  if (!shop) throw apiError('SHOP_NOT_FOUND', 'No shop is associated with this account', 404);
  return shop;
};

const garmentCreateMap = {
  orderId: 'order_id',
  tagNo: 'tag_no',
  garmentType: 'garment_type',
  dueDate: 'due_date',
  status: 'status',
  urgent: 'urgent',
  pricePaise: 'price_paise',
  liningPaise: 'lining_paise',
  hasSample: 'has_sample',
  notes: 'notes',
};

const garmentUpdateMap = {
  status: 'status',
  dueDate: 'due_date',
  urgent: 'urgent',
  hasSample: 'has_sample',
  pricePaise: 'price_paise',
  liningPaise: 'lining_paise',
  sampleReturnedAt: 'sample_returned_at',
  deliveredAt: 'delivered_at',
  notes: 'notes',
};

const camelToSnakeMap = (object, map) => {
  const result = {};
  for (const [camel, snake] of Object.entries(map)) {
    if (object[camel] !== undefined) result[snake] = object[camel];
  }
  return result;
};

export const listGarments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { status, tag, q, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);

  let query = client.from('garments').select('*').is('deleted_at', null).order('seq', { ascending: false }).limit(pageSize);
  if (status) {
    if (!isValidStatus(status)) {
      return sendJsonError(res, 400, 'INVALID_STATUS', `status must be one of ${STATUS_VALUES.join(', ')}`, { requestId: req.requestId });
    }
    query = query.eq('status', status);
  }
  if (tag) query = query.eq('tag_no', Number(tag));
  if (q) query = query.ilike('garment_type', `%${q}%`);
  if (cursor) query = query.lte('seq', Number(cursor));

  const { data, error } = await query;
  if (error) throw apiError('GARMENTS_LIST_FAILED', error.message, 500);

  const rows = data || [];
  return res.json({
    data: {
      garments: rows,
      nextCursor: rows.length > 0 ? rows[rows.length - 1].seq : null,
      hasMore: rows.length === pageSize,
    },
    requestId: req.requestId,
  });
};

export const createGarment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const body = req.body || {};
  const missing = requiredFields(body, ['orderId', 'tagNo', 'garmentType', 'dueDate']);
  if (missing.length > 0) {
    return sendJsonError(res, 400, 'MISSING_FIELDS', 'Missing required garment fields', {
      details: missing.map((f) => ({ field: f })),
      requestId: req.requestId,
    });
  }
  if (!isValidStatus(body.status ?? 'pending')) {
    return sendJsonError(res, 400, 'INVALID_STATUS', 'Invalid garment status', { requestId: req.requestId });
  }
  if (!isPositivePaise(body.tagNo)) {
    return sendJsonError(res, 400, 'INVALID_TAG_NO', 'tagNo must be a positive integer', { requestId: req.requestId });
  }
  if (!isNonNegativePaise(body.pricePaise ?? 0) || !isNonNegativePaise(body.liningPaise ?? 0)) {
    return sendJsonError(res, 400, 'INVALID_PRICE', 'pricePaise and liningPaise must be non-negative integers', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const insert = {
    shop_id: shop.id,
    ...camelToSnakeMap(body, garmentCreateMap),
    status: body.status ?? 'pending',
    urgent: body.urgent === true,
    has_sample: body.hasSample === true,
  };
  const { data, error } = await client.from('garments').insert(insert).select().single();
  if (error) throw apiError('GARMENT_CREATE_FAILED', error.message, 400);
  return res.status(201).json({ data: { garment: data }, requestId: req.requestId });
};

export const patchGarment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  if (!Number.isInteger(body.version)) {
    return sendJsonError(res, 400, 'MISSING_VERSION', 'version is required for optimistic concurrency', { requestId: req.requestId });
  }

  const update = camelToSnakeMap(body, garmentUpdateMap);
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable fields provided', { requestId: req.requestId });
  }
  if (update.status && !isValidStatus(update.status)) {
    return sendJsonError(res, 400, 'INVALID_STATUS', 'Invalid garment status', { requestId: req.requestId });
  }
  if (update.price_paise !== undefined && !isNonNegativePaise(update.price_paise)) {
    return sendJsonError(res, 400, 'INVALID_PRICE', 'pricePaise must be a non-negative integer', { requestId: req.requestId });
  }
  if (update.lining_paise !== undefined && !isNonNegativePaise(update.lining_paise)) {
    return sendJsonError(res, 400, 'INVALID_PRICE', 'liningPaise must be a non-negative integer', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const existing = await client.from('garments').select('id,seq,status,due_date,urgent,delivered_at').eq('id', id).eq('shop_id', shop.id).is('deleted_at', null).maybeSingle();
  if (existing.error) throw existing.error;
  if (!existing.data) {
    return sendJsonError(res, 404, 'GARMENT_NOT_FOUND', 'Garment not found or belongs to another shop', { requestId: req.requestId });
  }

  // Keep delivered_at accurate when status transitions into or out of delivered
  if (update.status !== undefined) {
    if (update.status === 'delivered' && update.delivered_at === undefined && !existing.data.delivered_at) {
      update.delivered_at = new Date().toISOString();
    } else if (update.status !== 'delivered' && existing.data.status === 'delivered' && update.delivered_at === undefined) {
      update.delivered_at = null;
    }
  }

  const updated = await client
    .from('garments')
    .update(update)
    .eq('id', id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .is('deleted_at', null)
    .select()
    .single();
  if (updated.error) {
    throw apiError('GARMENT_UPDATE_FAILED', updated.message, 409, { requestId: req.requestId });
  }
  if (!updated.data) {
    const current = await client.from('garments').select('id,seq,status,due_date,urgent').eq('id', id).eq('shop_id', shop.id).maybeSingle();
    return sendJsonError(res, 409, 'VERSION_CONFLICT', 'Garment was modified by another device', {
      details: [{ field: 'version', current: current.data?.version }],
      requestId: req.requestId,
    });
  }

  return res.json({ data: { garment: updated.data }, requestId: req.requestId });
};

export const getGarmentConflict = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);
  const current = await client.from('garments').select('*').eq('id', id).eq('shop_id', shop.id).is('deleted_at', null).maybeSingle();
  if (current.error) throw current.error;
  if (!current.data) {
    return sendJsonError(res, 404, 'GARMENT_NOT_FOUND', 'Garment not found', { requestId: req.requestId });
  }
  return res.json({ data: { garment: current.data }, requestId: req.requestId });
};

export const alterGarment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const shop = await getShop(client);
  const { dueDate } = req.body || {};
  if (!/^\d{4}-\d{2}-\d{2}$/.test(String(dueDate || ''))) {
    return sendJsonError(res, 400, 'INVALID_DUE_DATE', 'dueDate must be a date in YYYY-MM-DD format', { requestId: req.requestId });
  }

  const { data: garment, error: garmentError } = await client
    .from('garments')
    .select('*')
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (garmentError) throw apiError('GARMENT_LOOKUP_FAILED', garmentError.message, 500);
  if (!garment) return sendJsonError(res, 404, 'GARMENT_NOT_FOUND', 'Garment not found', { requestId: req.requestId });

  const nextCount = Number(garment.alteration_count || 0) + 1;
  const { data: updated, error: updateError } = await client
    .from('garments')
    .update({
      due_date: dueDate,
      alteration_count: nextCount,
      // Trigger allows delivered -> stitching when reopening a garment for alteration.
      status: garment.status === 'delivered' ? 'stitching' : 'pending',
      updated_at: new Date().toISOString(),
    })
    .eq('id', garment.id)
    .eq('shop_id', shop.id)
    .select()
    .single();
  if (updateError) throw apiError('GARMENT_UPDATE_FAILED', updateError.message, 500);

  return res.json({ data: { garment: updated }, requestId: req.requestId });
};

export default { listGarments, createGarment, patchGarment, getGarmentConflict, alterGarment };
