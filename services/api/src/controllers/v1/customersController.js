import { randomUUID } from 'node:crypto';
import { getClient, getShop } from './_common.js';
import { isUuid } from '../../config/validation.js';
import { formatOrderNo } from '../../utils/identifiers.js';

const normalizeName = (value) => String(value ?? '').trim();

export const listCustomers = async (req, res) => {
  const client = getClient(req);
  const { q, cursor, limit = 50 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 50, 1), 500);
  const shop = await getShop(client);

  let query = client
    .from('customers')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('seq', { ascending: false })
    .limit(pageSize);

  if (cursor) query = query.lte('seq', Number(cursor));
  if (q && String(q).trim()) {
    const escaped = String(q).trim().replace(/[%_,()]/g, '');
    if (escaped) {
      query = query.or(`name.ilike.%${escaped}%,phone.ilike.%${escaped}%`);
    }
  }

  const { data, error } = await query;
  if (error) throw error;

  const rows = data || [];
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

  const id = body.id ? String(body.id) : randomUUID();
  if (!isUuid(id)) {
    return res.status(400).json({ error: { code: 'INVALID_ID', message: 'id must be a valid UUID', details: [], requestId: req.requestId } });
  }

  const shop = await getShop(client);
  const existing = await client
    .from('customers')
    .select('*')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .maybeSingle();
  if (existing.data) {
    return res.status(200).json({ data: { customer: existing.data, idempotentReplay: true }, requestId: req.requestId });
  }

  const { data, error } = await client
    .from('customers')
    .insert({
      id,
      shop_id: shop.id,
      household_id: body.householdId ?? body.household_id ?? null,
      name,
      phone: phone || null,
      notes: body.notes ?? null,
    })
    .select()
    .single();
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

  const [ordersResult, balancesResult, measurementsResult] = await Promise.all([
    client
      .from('orders')
      .select('*')
      .eq('customer_id', customer.id)
      .eq('shop_id', shop.id)
      .is('deleted_at', null)
      .order('seq', { ascending: false })
      .limit(50),
    client
      .from('order_balances')
      .select('*')
      .eq('customer_id', customer.id)
      .eq('shop_id', shop.id),
    client
      .from('measurements')
      .select('*')
      .eq('customer_id', customer.id)
      .eq('shop_id', shop.id)
      .is('deleted_at', null)
      .order('updated_at', { ascending: false }),
  ]);
  if (ordersResult.error) throw ordersResult.error;
  if (balancesResult.error) throw balancesResult.error;
  if (measurementsResult.error) throw measurementsResult.error;

  const balanceMap = new Map((balancesResult.data || []).map((b) => [b.order_id, b]));
  const orders = (ordersResult.data || []).map((o) => {
    const b = balanceMap.get(o.id);
    return {
      ...o,
      order_code: formatOrderNo(o.order_no),
      total_paise: Number(b?.total_paise ?? 0),
      paid_paise: Number(b?.paid_paise ?? 0),
      balance_paise: Number(b?.balance_paise ?? 0),
    };
  });

  return res.json({
    data: {
      customer,
      orders,
      measurements: measurementsResult.data || [],
    },
    requestId: req.requestId,
  });
};

export const patchCustomer = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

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
  if (body.phone !== undefined) update.phone = body.phone ? String(body.phone).trim() : null;
  if (body.notes !== undefined) update.notes = body.notes ?? null;
  if (Object.keys(update).length === 0) {
    return res.status(400).json({ error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId } });
  }

  // Server-ordered LWW partial update for ordinary customer record.
  const { data, error } = await client
    .from('customers')
    .update(update)
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return res.status(404).json({ error: { code: 'CUSTOMER_NOT_FOUND', message: 'Customer not found', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { customer: data }, requestId: req.requestId });
};

export const deleteCustomer = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);

  const { data, error } = await client
    .from('customers')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return res.status(404).json({ error: { code: 'CUSTOMER_NOT_FOUND', message: 'Customer not found or belongs to another shop', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { customer: data }, requestId: req.requestId });
};

export default { listCustomers, createCustomer, getCustomer, patchCustomer, deleteCustomer };
