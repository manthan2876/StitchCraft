import { randomUUID } from 'node:crypto';
import { createPerUserClient } from '../../config/supabase.js';
import {
  STATUS_VALUES,
  isIsoDate,
  isNonNegativePaise,
  isUuid,
  isValidStatus,
  apiError,
} from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';
import { getShop, sendStale } from './_common.js';

export const listGarments = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { status, orderId, q, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);
  const shop = await getShop(client);

  let query = client
    .from('garments')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('seq', { ascending: false })
    .limit(pageSize);

  if (orderId) query = query.eq('order_id', orderId);
  if (status) {
    if (!isValidStatus(status)) {
      return sendJsonError(res, 400, 'INVALID_STATUS', `status must be one of ${STATUS_VALUES.join(', ')}`, { requestId: req.requestId });
    }
    query = query.eq('status', status);
  }
  if (q && String(q).trim()) {
    const escaped = String(q).trim().replace(/[%_,()]/g, '');
    if (escaped) query = query.ilike('type_name', `%${escaped}%`);
  }
  if (cursor) query = query.lte('seq', Number(cursor));

  const { data, error } = await query;
  if (error) throw apiError('GARMENTS_LIST_FAILED', error.message, { status: 500 });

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
  const id = body.id ? String(body.id) : randomUUID();
  if (!isUuid(id)) {
    return sendJsonError(res, 400, 'INVALID_ID', 'id must be a valid UUID', { requestId: req.requestId });
  }

  const orderId = body.orderId ?? body.order_id;
  const typeName = String(body.typeName ?? body.type_name ?? body.garmentType ?? '').trim();
  const dueDate = body.dueDate ?? body.due_date;
  if (!orderId || !typeName || !isIsoDate(dueDate)) {
    return sendJsonError(res, 400, 'MISSING_FIELDS', 'orderId, typeName, and dueDate (YYYY-MM-DD) are required', { requestId: req.requestId });
  }

  const status = body.status ?? 'pending';
  if (!isValidStatus(status)) {
    return sendJsonError(res, 400, 'INVALID_STATUS', 'Invalid garment status', { requestId: req.requestId });
  }

  const pricePaise = Number(body.pricePaise ?? body.price_paise ?? 0);
  const liningPaise = Number(body.liningPaise ?? body.lining_paise ?? 0);
  if (!isNonNegativePaise(pricePaise) || !isNonNegativePaise(liningPaise)) {
    return sendJsonError(res, 400, 'INVALID_PRICE', 'pricePaise and liningPaise must be non-negative integers', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const { data, error } = await client
    .from('garments')
    .insert({
      id,
      shop_id: shop.id,
      order_id: orderId,
      garment_type_id: body.garmentTypeId ?? body.garment_type_id ?? null,
      type_name: typeName,
      measurements: body.measurements && typeof body.measurements === 'object' ? body.measurements : null,
      due_date: dueDate,
      status,
      urgent: Boolean(body.urgent),
      price_paise: pricePaise,
      lining_paise: liningPaise,
      cloth_photo_path: body.clothPhotoPath ?? body.cloth_photo_path ?? null,
      sample_photo_path: body.samplePhotoPath ?? body.sample_photo_path ?? null,
      design_photo_path: body.designPhotoPath ?? body.design_photo_path ?? null,
      notes: body.notes ?? null,
    })
    .select()
    .single();
  if (error) {
    const code = /ORDER_CLOSED/.test(error.message || '') ? 'ORDER_CLOSED' : 'GARMENT_CREATE_FAILED';
    return sendJsonError(res, 409, code, error.message, { requestId: req.requestId });
  }

  return res.status(201).json({ data: { garment: data }, requestId: req.requestId });
};

export const patchGarment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const body = req.body || {};
  const baseVersion = body.baseVersion ?? body.base_version ?? body.version;
  if (!Number.isInteger(baseVersion)) {
    return sendJsonError(res, 400, 'MISSING_VERSION', 'version is required for garment edits', { requestId: req.requestId });
  }

  const shop = await getShop(client);
  const { data: existing, error: lookupError } = await client
    .from('garments')
    .select('*')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (lookupError) throw lookupError;
  if (!existing) {
    return sendJsonError(res, 404, 'GARMENT_NOT_FOUND', 'Garment not found or belongs to another shop', { requestId: req.requestId });
  }
  if (existing.version !== baseVersion) {
    return sendStale(res, req, 'STALE_VERSION', 'This garment changed, please review', existing);
  }

  const mutationId = body.mutationId || body.mutation_id || randomUUID();
  const payload = {};
  if (body.garmentTypeId !== undefined || body.garment_type_id !== undefined) {
    payload.garment_type_id = body.garmentTypeId ?? body.garment_type_id ?? null;
  }
  if (body.typeName !== undefined || body.type_name !== undefined) {
    payload.type_name = body.typeName ?? body.type_name;
  }
  if (body.measurements !== undefined) payload.measurements = body.measurements;
  if (Array.isArray(body.removeMeasurementKeys || body.remove_measurement_keys)) {
    payload.remove_measurement_keys = body.removeMeasurementKeys || body.remove_measurement_keys;
  }
  if (body.dueDate !== undefined || body.due_date !== undefined) payload.due_date = body.dueDate ?? body.due_date;
  if (body.status !== undefined) {
    if (!isValidStatus(body.status)) {
      return sendJsonError(res, 400, 'INVALID_STATUS', 'Invalid garment status', { requestId: req.requestId });
    }
    payload.status = body.status;
  }
  if (body.urgent !== undefined) payload.urgent = Boolean(body.urgent);
  if (body.pricePaise !== undefined || body.price_paise !== undefined) {
    const val = Number(body.pricePaise ?? body.price_paise);
    if (!isNonNegativePaise(val)) return sendJsonError(res, 400, 'INVALID_PRICE', 'pricePaise must be non-negative', { requestId: req.requestId });
    payload.price_paise = val;
  }
  if (body.liningPaise !== undefined || body.lining_paise !== undefined) {
    const val = Number(body.liningPaise ?? body.lining_paise);
    if (!isNonNegativePaise(val)) return sendJsonError(res, 400, 'INVALID_PRICE', 'liningPaise must be non-negative', { requestId: req.requestId });
    payload.lining_paise = val;
  }
  if (body.sampleReturnedAt !== undefined || body.sample_returned_at !== undefined) {
    payload.sample_returned_at = body.sampleReturnedAt ?? body.sample_returned_at ?? null;
  }
  if (body.clothPhotoPath !== undefined || body.cloth_photo_path !== undefined) {
    payload.cloth_photo_path = body.clothPhotoPath ?? body.cloth_photo_path ?? null;
  }
  if (body.samplePhotoPath !== undefined || body.sample_photo_path !== undefined) {
    payload.sample_photo_path = body.samplePhotoPath ?? body.sample_photo_path ?? null;
  }
  if (body.designPhotoPath !== undefined || body.design_photo_path !== undefined) {
    payload.design_photo_path = body.designPhotoPath ?? body.design_photo_path ?? null;
  }
  if (body.notes !== undefined) payload.notes = body.notes ?? null;

  if (Object.keys(payload).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable fields provided', { requestId: req.requestId });
  }

  const { data: rpcRes, error } = await client.rpc('apply_sync_mutation', {
    p_mutation_id: mutationId,
    p_entity_type: 'garments',
    p_operation: 'update',
    p_entity_id: id,
    p_payload: payload,
    p_base_version: baseVersion,
  });
  if (error) throw apiError('GARMENT_UPDATE_FAILED', error.message, { status: 409 });

  if (rpcRes?.status === 'stale') {
    return sendStale(res, req, rpcRes.code || 'STALE_VERSION', rpcRes.message || 'This garment changed, please review', rpcRes.server_row);
  }

  return res.json({ data: { garment: rpcRes?.row }, requestId: req.requestId });
};

export const alterGarment = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const body = req.body || {};
  const delta = body.alterationDelta ?? body.alteration_delta ?? 1;
  if (!Number.isInteger(delta) || delta === 0) {
    return sendJsonError(res, 400, 'INVALID_DELTA', 'alterationDelta must be a non-zero integer', { requestId: req.requestId });
  }
  const mutationId = body.mutationId || body.mutation_id || randomUUID();
  const payload = { alteration_delta: delta };
  if (body.status !== undefined && isValidStatus(body.status)) payload.status = body.status;
  if (body.notes !== undefined) payload.notes = body.notes;

  const { data: rpcRes, error } = await client.rpc('apply_sync_mutation', {
    p_mutation_id: mutationId,
    p_entity_type: 'garments',
    p_operation: 'alteration',
    p_entity_id: req.params.id,
    p_payload: payload,
    p_base_version: null,
  });
  if (error) {
    const status = /NOT_FOUND/.test(error.message || '') ? 404 : 400;
    return sendJsonError(res, status, error.code || 'ALTERATION_FAILED', error.message, { requestId: req.requestId });
  }

  return res.json({ data: { garment: rpcRes?.row }, requestId: req.requestId });
};

export default { listGarments, createGarment, patchGarment, alterGarment };
