import { randomUUID } from 'node:crypto';
import { getClient, getShop } from './_common.js';
import { isUuid } from '../../config/validation.js';

export const listMeasurements = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const limit = Math.min(Math.max(Number(req.query.limit) || 200, 1), 500);
  const offset = Math.max(Number(req.query.offset) || 0, 0);

  let query = client
    .from('measurements')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('updated_at', { ascending: false })
    .range(offset, offset + limit - 1);

  if (req.query.customerId) {
    query = query.eq('customer_id', String(req.query.customerId));
  }
  if (req.query.garmentTypeId) {
    query = query.eq('garment_type_id', String(req.query.garmentTypeId));
  }

  const { data, error } = await query;
  if (error) throw error;

  return res.json({ data: { measurements: data || [] }, requestId: req.requestId });
};

export const listCustomerMeasurements = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id: customerId } = req.params;

  let query = client
    .from('measurements')
    .select('*')
    .eq('shop_id', shop.id)
    .eq('customer_id', customerId)
    .is('deleted_at', null)
    .order('updated_at', { ascending: false });

  if (req.query.garmentTypeId) {
    query = query.eq('garment_type_id', String(req.query.garmentTypeId));
  }

  const { data, error } = await query;
  if (error) throw error;

  return res.json({ data: { measurements: data || [] }, requestId: req.requestId });
};

export const createCustomerMeasurement = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id: customerId } = req.params;
  const body = req.body || {};

  const id = body.id ? String(body.id) : randomUUID();
  if (!isUuid(id)) {
    return res.status(400).json({
      error: { code: 'INVALID_ID', message: 'id must be a valid UUID', details: [], requestId: req.requestId },
    });
  }

  const dataObj = body.data;
  if (!dataObj || typeof dataObj !== 'object' || Array.isArray(dataObj)) {
    return res.status(400).json({
      error: { code: 'INVALID_DATA', message: 'data must be a JSON object', details: [], requestId: req.requestId },
    });
  }

  const { data: customer, error: customerError } = await client
    .from('customers')
    .select('id')
    .eq('id', customerId)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (customerError) throw customerError;
  if (!customer) {
    return res.status(404).json({
      error: { code: 'CUSTOMER_NOT_FOUND', message: 'Customer not found', details: [], requestId: req.requestId },
    });
  }

  const existing = await client
    .from('measurements')
    .select('*')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .maybeSingle();
  if (existing.data) {
    return res.status(200).json({ data: { measurement: existing.data, idempotentReplay: true }, requestId: req.requestId });
  }

  const { data, error } = await client
    .from('measurements')
    .insert({
      id,
      shop_id: shop.id,
      customer_id: customerId,
      garment_type_id: body.garmentTypeId ?? body.garment_type_id ?? null,
      data: dataObj,
    })
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { measurement: data }, requestId: req.requestId });
};

export const patchMeasurement = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  const payload = {};

  if (body.garmentTypeId !== undefined || body.garment_type_id !== undefined) {
    payload.garment_type_id = body.garmentTypeId ?? body.garment_type_id ?? null;
  }
  if (body.data !== undefined) {
    if (!body.data || typeof body.data !== 'object' || Array.isArray(body.data)) {
      return res.status(400).json({
        error: { code: 'INVALID_DATA', message: 'data must be a JSON object', details: [], requestId: req.requestId },
      });
    }
    payload.data = body.data;
  }
  if (Array.isArray(body.removeKeys || body.remove_keys)) {
    payload.remove_keys = body.removeKeys || body.remove_keys;
  }
  if (Object.keys(payload).length === 0) {
    return res.status(400).json({
      error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId },
    });
  }

  // Delegate to atomic apply_sync_mutation so measurements.data is key-merged (never blindly replaced).
  const mutationId = body.mutationId || body.mutation_id || randomUUID();
  const { data: rpcRes, error } = await client.rpc('apply_sync_mutation', {
    p_mutation_id: mutationId,
    p_entity_type: 'measurements',
    p_operation: 'update',
    p_entity_id: req.params.id,
    p_payload: payload,
    p_base_version: null,
  });
  if (error) {
    const status = /NOT_FOUND/.test(error.message || '') ? 404 : 400;
    return res.status(status).json({
      error: { code: error.code || 'MEASUREMENT_UPDATE_FAILED', message: error.message, details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { measurement: rpcRes?.row }, requestId: req.requestId });
};

export const deleteMeasurement = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);

  const { data, error } = await client
    .from('measurements')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return res.status(404).json({
      error: { code: 'MEASUREMENT_NOT_FOUND', message: 'Measurement not found or belongs to another shop', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { measurement: data }, requestId: req.requestId });
};

export default {
  listMeasurements,
  listCustomerMeasurements,
  createCustomerMeasurement,
  patchMeasurement,
  deleteMeasurement,
};
