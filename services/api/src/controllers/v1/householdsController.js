import { randomUUID } from 'node:crypto';
import { getClient, getShop } from './_common.js';
import { isUuid } from '../../config/validation.js';
import { formatOrderNo } from '../../utils/identifiers.js';

const normalize = (value) => String(value ?? '').trim();

export const listHouseholds = async (req, res) => {
  const client = getClient(req);
  const { q, cursor, limit = 100 } = req.query;
  const pageSize = Math.min(Math.max(Number(limit) || 100, 1), 500);
  const shop = await getShop(client);

  let query = client
    .from('households')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('seq', { ascending: false })
    .limit(pageSize);
  if (cursor) query = query.lte('seq', Number(cursor));

  const [{ data, error }, balancesRes, membersRes] = await Promise.all([
    query,
    client.from('order_balances').select('household_id,balance_paise').eq('shop_id', shop.id),
    client
      .from('customers')
      .select('id,household_id,name,phone')
      .eq('shop_id', shop.id)
      .is('deleted_at', null),
  ]);
  if (error) throw error;

  const balanceMap = new Map();
  for (const row of balancesRes.data || []) {
    if (!row.household_id) continue;
    balanceMap.set(row.household_id, (balanceMap.get(row.household_id) || 0) + Number(row.balance_paise || 0));
  }
  const memberCountMap = new Map();
  for (const member of membersRes.data || []) {
    if (!member.household_id) continue;
    memberCountMap.set(member.household_id, (memberCountMap.get(member.household_id) || 0) + 1);
  }

  const rows = (data || [])
    .filter((h) => {
      if (!q) return true;
      const needle = String(q).toLowerCase();
      return (
        String(h.family_name || '').toLowerCase().includes(needle) ||
        String(h.phone || '').toLowerCase().includes(needle) ||
        String(h.area || '').toLowerCase().includes(needle)
      );
    })
    .map((h) => ({
      ...h,
      memberCount: memberCountMap.get(h.id) || 0,
      balancePaise: balanceMap.get(h.id) || 0,
    }));

  return res.json({
    data: {
      households: rows,
      nextCursor: rows.length > 0 ? rows[rows.length - 1].seq : null,
      hasMore: (data || []).length === pageSize,
    },
    requestId: req.requestId,
  });
};

export const createHousehold = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  const familyName = normalize(body.familyName ?? body.family_name);
  if (familyName.length < 2) {
    return res.status(400).json({
      error: { code: 'INVALID_FAMILY_NAME', message: 'Family name must be at least 2 characters', details: [], requestId: req.requestId },
    });
  }

  const id = body.id ? String(body.id) : randomUUID();
  if (!isUuid(id)) {
    return res.status(400).json({
      error: { code: 'INVALID_ID', message: 'id must be a valid UUID', details: [], requestId: req.requestId },
    });
  }

  const shop = await getShop(client);
  const existing = await client
    .from('households')
    .select('*')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .maybeSingle();
  if (existing.data) {
    return res.status(200).json({ data: { household: existing.data, idempotentReplay: true }, requestId: req.requestId });
  }

  const { data, error } = await client
    .from('households')
    .insert({
      id,
      shop_id: shop.id,
      family_name: familyName,
      phone: normalize(body.phone) || null,
      address: normalize(body.address) || null,
      area: normalize(body.area) || null,
    })
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { household: data }, requestId: req.requestId });
};

export const getHousehold = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { data: household, error } = await client
    .from('households')
    .select('*')
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (error) throw error;
  if (!household) {
    return res.status(404).json({
      error: { code: 'HOUSEHOLD_NOT_FOUND', message: 'Family not found', details: [], requestId: req.requestId },
    });
  }

  const [{ data: members, error: membersErr }, { data: balanceRows }] = await Promise.all([
    client
      .from('customers')
      .select('*')
      .eq('household_id', household.id)
      .eq('shop_id', shop.id)
      .is('deleted_at', null)
      .order('name', { ascending: true }),
    client
      .from('order_balances')
      .select('order_id,total_paise,paid_paise,balance_paise')
      .eq('household_id', household.id)
      .eq('shop_id', shop.id),
  ]);
  if (membersErr) throw membersErr;

  const balanceMap = new Map((balanceRows || []).map((b) => [b.order_id, b]));
  const totalBalancePaise = (balanceRows || []).reduce((s, r) => s + Number(r.balance_paise || 0), 0);

  const memberIds = (members || []).map((m) => m.id);
  let orders = [];
  if (memberIds.length > 0) {
    const { data: orderRows, error: ordersErr } = await client
      .from('orders')
      .select('*')
      .eq('shop_id', shop.id)
      .in('customer_id', memberIds)
      .is('deleted_at', null)
      .order('seq', { ascending: false })
      .limit(100);
    if (ordersErr) throw ordersErr;
    orders = (orderRows || []).map((o) => {
      const b = balanceMap.get(o.id);
      return {
        ...o,
        order_code: formatOrderNo(o.order_no),
        total_paise: Number(b?.total_paise ?? 0),
        paid_paise: Number(b?.paid_paise ?? 0),
        balance_paise: Number(b?.balance_paise ?? 0),
      };
    });
  }

  return res.json({
    data: {
      household,
      members: members || [],
      orders,
      balancePaise: totalBalancePaise,
    },
    requestId: req.requestId,
  });
};

export const patchHousehold = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  const update = {};
  if (body.familyName !== undefined || body.family_name !== undefined) {
    const familyName = normalize(body.familyName ?? body.family_name);
    if (familyName.length < 2) {
      return res.status(400).json({
        error: { code: 'INVALID_FAMILY_NAME', message: 'Family name must be at least 2 characters', details: [], requestId: req.requestId },
      });
    }
    update.family_name = familyName;
  }
  if (body.phone !== undefined) update.phone = normalize(body.phone) || null;
  if (body.address !== undefined) update.address = normalize(body.address) || null;
  if (body.area !== undefined) update.area = normalize(body.area) || null;
  if (Object.keys(update).length === 0) {
    return res.status(400).json({
      error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId },
    });
  }

  const { data, error } = await client
    .from('households')
    .update(update)
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return res.status(404).json({
      error: { code: 'HOUSEHOLD_NOT_FOUND', message: 'Family not found', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { household: data }, requestId: req.requestId });
};

export const deleteHousehold = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);

  const { data, error } = await client
    .from('households')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return res.status(404).json({
      error: { code: 'HOUSEHOLD_NOT_FOUND', message: 'Family not found or belongs to another shop', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { household: data }, requestId: req.requestId });
};

export default {
  listHouseholds,
  createHousehold,
  getHousehold,
  patchHousehold,
  deleteHousehold,
};
