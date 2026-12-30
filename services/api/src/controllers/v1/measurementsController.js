import { getClient, getShop } from './_common.js';

const normalizeText = (value) => String(value ?? '').trim();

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
  if (req.query.garmentType) {
    query = query.eq('garment_type', normalizeText(req.query.garmentType).toLowerCase());
  }

  const { data, error } = await query;
  if (error) throw error;

  return res.json({ data: { measurements: data || [] }, requestId: req.requestId });
};

export const listCustomerMeasurements = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id: customerId } = req.params;
  const { garmentType } = req.query;

  let query = client
    .from('measurements')
    .select('*')
    .eq('shop_id', shop.id)
    .eq('customer_id', customerId)
    .is('deleted_at', null)
    .order('updated_at', { ascending: false });

  if (garmentType) {
    query = query.eq('garment_type', normalizeText(garmentType).toLowerCase());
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
  const garmentType = normalizeText(body.garmentType || body.garment_type).toLowerCase();

  if (!garmentType) {
    return res.status(400).json({
      error: { code: 'INVALID_GARMENT_TYPE', message: 'garmentType is required', details: [], requestId: req.requestId },
    });
  }
  if (!body.values || typeof body.values !== 'object' || Array.isArray(body.values)) {
    return res.status(400).json({
      error: { code: 'INVALID_VALUES', message: 'values must be a JSON object', details: [], requestId: req.requestId },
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

  const takenOn = body.takenOn || body.taken_on || new Date().toISOString().slice(0, 10);
  const { data, error } = await client
    .from('measurements')
    .insert({
      shop_id: shop.id,
      customer_id: customerId,
      garment_type: garmentType,
      values: body.values,
      taken_on: takenOn,
    })
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { measurement: data }, requestId: req.requestId });
};

export const patchMeasurement = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  if (!Number.isInteger(body.version)) {
    return res.status(400).json({
      error: { code: 'MISSING_VERSION', message: 'version is required', details: [], requestId: req.requestId },
    });
  }

  const update = {};
  if (body.garmentType !== undefined || body.garment_type !== undefined) {
    const garmentType = normalizeText(body.garmentType ?? body.garment_type).toLowerCase();
    if (!garmentType) {
      return res.status(400).json({
        error: { code: 'INVALID_GARMENT_TYPE', message: 'garmentType cannot be empty', details: [], requestId: req.requestId },
      });
    }
    update.garment_type = garmentType;
  }
  if (body.values !== undefined) {
    if (!body.values || typeof body.values !== 'object' || Array.isArray(body.values)) {
      return res.status(400).json({
        error: { code: 'INVALID_VALUES', message: 'values must be a JSON object', details: [], requestId: req.requestId },
      });
    }
    update.values = body.values;
  }
  if (body.takenOn !== undefined || body.taken_on !== undefined) {
    update.taken_on = body.takenOn ?? body.taken_on ?? null;
  }
  if (Object.keys(update).length === 0) {
    return res.status(400).json({
      error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId },
    });
  }

  const { data, error } = await client
    .from('measurements')
    .update(update)
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .is('deleted_at', null)
    .select()
    .single();

  if (error || !data) {
    return res.status(409).json({
      error: { code: 'VERSION_CONFLICT', message: 'Measurement was modified by another device', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { measurement: data }, requestId: req.requestId });
};

export const deleteMeasurement = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  if (body.version !== undefined && !Number.isInteger(body.version)) {
    return res.status(400).json({
      error: { code: 'INVALID_VERSION', message: 'version must be an integer', details: [], requestId: req.requestId },
    });
  }

  let query = client
    .from('measurements')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);

  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data, error } = await query.select().single();
  if (error || !data) {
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
