import { getClient } from './_common.js';
import { sendJsonError } from '../../config/apiError.js';

export const createShop = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  const name = String(body.name || '').trim();
  if (name.length < 2) {
    return sendJsonError(res, 400, 'INVALID_SHOP_NAME', 'Shop name must be at least 2 characters', { requestId: req.requestId });
  }

  const { data: existing } = await client.from('shops').select('*').eq('owner_id', req.user.supabaseId).maybeSingle();
  if (existing) {
    return res.status(200).json({ data: { shop: existing }, requestId: req.requestId });
  }

  const { data, error } = await client
    .from('shops')
    .insert({
      owner_id: req.user.supabaseId,
      name,
      phone: body.phone ? String(body.phone).trim() : null,
      address: body.address ? String(body.address).trim() : null,
      upi_id: body.upiId || body.upi_id || null,
      daily_capacity: Number.isInteger(Number(body.dailyCapacity)) && Number(body.dailyCapacity) > 0 ? Number(body.dailyCapacity) : 3,
      logo_path: body.logoPath || body.logo_path || null,
    })
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { shop: data }, requestId: req.requestId });
};

export const updateShop = async (req, res) => {
  const client = getClient(req);
  const { id } = req.params;
  const body = req.body || {};

  const update = {};
  if (body.name !== undefined) {
    const name = String(body.name).trim();
    if (name.length < 2) {
      return sendJsonError(res, 400, 'INVALID_SHOP_NAME', 'Shop name must be at least 2 characters', { requestId: req.requestId });
    }
    update.name = name;
  }
  if (body.phone !== undefined) update.phone = body.phone ? String(body.phone).trim() : null;
  if (body.address !== undefined) update.address = body.address ? String(body.address).trim() : null;
  if (body.upiId !== undefined || body.upi_id !== undefined) update.upi_id = body.upiId ?? body.upi_id ?? null;
  if (body.dailyCapacity !== undefined || body.daily_capacity !== undefined) {
    const cap = Number(body.dailyCapacity ?? body.daily_capacity);
    if (!Number.isInteger(cap) || cap <= 0) {
      return sendJsonError(res, 400, 'INVALID_CAPACITY', 'dailyCapacity must be a positive integer', { requestId: req.requestId });
    }
    update.daily_capacity = cap;
  }
  if (body.logoPath !== undefined || body.logo_path !== undefined) {
    update.logo_path = body.logoPath ?? body.logo_path ?? null;
  }
  if (Object.keys(update).length === 0) {
    return sendJsonError(res, 400, 'NO_FIELDS', 'No updatable shop fields provided', { requestId: req.requestId });
  }

  const { data, error } = await client
    .from('shops')
    .update(update)
    .eq('id', id)
    .eq('owner_id', req.user.supabaseId)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return sendJsonError(res, 404, 'SHOP_NOT_FOUND', 'Shop not found', { requestId: req.requestId });
  }

  return res.json({ data: { shop: data }, requestId: req.requestId });
};

export const deleteShop = async (req, res) => {
  const client = getClient(req);
  const { id } = req.params;
  const body = req.body || {};

  if (body.confirm !== 'DELETE') {
    return sendJsonError(res, 400, 'CONFIRM_REQUIRED', 'Send confirm=DELETE to remove this shop', { requestId: req.requestId });
  }

  const now = new Date();
  const purgeAfter = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
  const { data, error } = await client
    .from('shops')
    .update({
      deletion_requested_at: now.toISOString(),
      purge_after_at: purgeAfter.toISOString(),
    })
    .eq('id', id)
    .eq('owner_id', req.user.supabaseId)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return sendJsonError(res, 404, 'SHOP_NOT_FOUND', 'Shop not found', { requestId: req.requestId });
  }

  return res.json({ data: { shop: data, scheduledForDeletion: true, purgeAfterAt: purgeAfter.toISOString() }, requestId: req.requestId });
};

export default { createShop, updateShop, deleteShop };
