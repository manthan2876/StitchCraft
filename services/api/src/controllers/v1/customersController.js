import { getClient, getShop } from './_common.js';

const normalizeName = (value) => String(value ?? '').trim();

export const listCustomers = async (req, res) => {
  const client = getClient(req);
  const { q, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);
  const shop = await getShop(client);

  let query = client.from('customers').select('*').eq('shop_id', shop.id).is('deleted_at', null).order('seq', { ascending: false }).limit(pageSize);
  if (cursor) query = query.lte('seq', Number(cursor));

  const { data, error } = await query;
  if (error) throw error;

  const rows = (data || []).filter((customer) => {
    if (!q) return true;
    const needle = String(q).toLowerCase();
    return String(customer.name || '').toLowerCase().includes(needle)
      || String(customer.phone || '').toLowerCase().includes(needle);
  });

  return res.json({
    data: {
      customers: rows,
      nextCursor: rows.length > 0 ? rows[rows.length - 1].seq : null,
      hasMore: rows.length === pageSize,
    },
    requestId: req.requestId,
  });
};

export const createCustomer = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  const name = normalizeName(body.name);
  const phone = body.phone !== undefined && body.phone !== null ? String(body.phone).trim() : '';
  if (!name || name.length < 2) {
    return res.status(400).json({ error: { code: 'INVALID_NAME', message: 'Name must be at least 2 characters', details: [], requestId: req.requestId } });
  }

  const shop = await getShop(client);
  const { data, error } = await client.from('customers').insert({
    shop_id: shop.id,
    household_id: body.householdId || body.household_id || null,
    name,
    phone: phone || null,
    email: body.email || null,
    address: body.address !== undefined ? (String(body.address || '').trim() || null) : null,
    notes: body.notes || null,
  }).select().single();
  if (error) throw error;

  return res.status(201).json({ data: { customer: data }, requestId: req.requestId });
};

export const getCustomer = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { data: customer, error } = await client
    .from('customers')
    .select('*')
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (error) throw error;
  if (!customer) {
    return res.status(404).json({ error: { code: 'CUSTOMER_NOT_FOUND', message: 'Customer not found', details: [], requestId: req.requestId } });
  }

  const { data: orders, error: ordersError } = await client
    .from('orders')
    .select('*')
    .eq('customer_id', customer.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('seq', { ascending: false })
    .limit(50);
  if (ordersError) throw ordersError;

  return res.json({ data: { customer, orders: orders || [] }, requestId: req.requestId });
};

export const patchCustomer = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};
  if (!Number.isInteger(body.version)) {
    return res.status(400).json({ error: { code: 'MISSING_VERSION', message: 'version is required', details: [], requestId: req.requestId } });
  }

  const update = {};
  if (body.name !== undefined) {
    const name = normalizeName(body.name);
    if (name.length < 2) {
      return res.status(400).json({ error: { code: 'INVALID_NAME', message: 'Name must be at least 2 characters', details: [], requestId: req.requestId } });
    }
    update.name = name;
  }
  if (body.householdId !== undefined || body.household_id !== undefined) {
    update.household_id = body.householdId ?? body.household_id ?? null;
  }
  if (body.phone !== undefined) update.phone = String(body.phone).trim();
  if (body.email !== undefined) update.email = body.email || null;
  if (body.address !== undefined) update.address = String(body.address || '').trim() || null;
  if (body.notes !== undefined) update.notes = body.notes;
  if (Object.keys(update).length === 0) {
    return res.status(400).json({ error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId } });
  }

  const { data, error } = await client
    .from('customers')
    .update(update)
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .is('deleted_at', null)
    .select()
    .single();
  if (error || !data) {
    return res.status(409).json({ error: { code: 'VERSION_CONFLICT', message: 'Customer was modified by another device', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { customer: data }, requestId: req.requestId });
};

export const deleteCustomer = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};
  if (body.version !== undefined && !Number.isInteger(body.version)) {
    return res.status(400).json({ error: { code: 'INVALID_VERSION', message: 'version must be an integer', details: [], requestId: req.requestId } });
  }

  let query = client.from('customers').update({ deleted_at: new Date().toISOString() }).eq('id', req.params.id).eq('shop_id', shop.id).is('deleted_at', null);
  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data, error } = await query.select().single();
  if (error || !data) {
    return res.status(404).json({ error: { code: 'CUSTOMER_NOT_FOUND', message: 'Customer not found or belongs to another shop', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { customer: data }, requestId: req.requestId });
};

export default { listCustomers, createCustomer, getCustomer, patchCustomer, deleteCustomer };