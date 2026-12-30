import { createPerUserClient } from '../../config/supabase.js';
import { sendJsonError } from '../../config/apiError.js';
import { isValidLanguage } from '../../config/validation.js';
import { getShop } from './_common.js';

export const bootstrapMe = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const supabaseUser = req.supabaseUser;
  if (!supabaseUser?.id) {
    return sendJsonError(res, 401, 'UNAUTHENTICATED', 'Sign in required', { requestId: req.requestId });
  }

  const {
    shopName,
    ownerName,
    language,
    phone,
    address,
    upiId,
    logoPath,
    dailyCapacity,
  } = req.body || {};

  if (!shopName || String(shopName).trim().length === 0) {
    return sendJsonError(res, 400, 'SHOP_NAME_REQUIRED', 'shopName is required', { requestId: req.requestId });
  }
  if (language !== undefined && !isValidLanguage(language)) {
    return sendJsonError(res, 400, 'INVALID_LANGUAGE', 'language must be gu, en, or hi', { requestId: req.requestId });
  }

  const existing = await client.from('shops').select('*').limit(1);
  if (existing.error) throw existing.error;

  let shop = existing.data?.[0];
  if (!shop) {
    const created = await client
      .from('shops')
      .insert({
        owner_id: supabaseUser.id,
        owner_name: ownerName ? String(ownerName).trim() : null,
        language: language || 'gu',
        name: String(shopName).trim(),
        phone: phone || null,
        address: address || null,
        upi_id: upiId || null,
        logo_path: logoPath || null,
        daily_capacity: Number.isInteger(dailyCapacity) && dailyCapacity > 0 ? dailyCapacity : 3,
      })
      .select()
      .single();
    if (created.error) throw created.error;
    shop = created.data;
  } else {
    const updates = {
      name: String(shopName).trim(),
    };
    if (ownerName !== undefined) updates.owner_name = ownerName ? String(ownerName).trim() : null;
    if (language !== undefined) updates.language = language;
    if (phone !== undefined) updates.phone = phone || null;
    if (address !== undefined) updates.address = address || null;
    if (upiId !== undefined) updates.upi_id = upiId || null;
    if (logoPath !== undefined) updates.logo_path = logoPath || null;
    if (Number.isInteger(dailyCapacity) && dailyCapacity > 0) updates.daily_capacity = dailyCapacity;
    const updated = await client.from('shops').update(updates).eq('id', shop.id).select().single();
    if (updated.error) throw updated.error;
    shop = updated.data;
  }

  return res.json({ data: { shop }, requestId: req.requestId });
};

export const getMe = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const supabaseUser = req.supabaseUser;
  if (!supabaseUser?.id) {
    return sendJsonError(res, 401, 'UNAUTHENTICATED', 'Sign in required', { requestId: req.requestId });
  }

  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw error;

  return res.json({
    data: {
      user: {
        id: supabaseUser.id,
        email: supabaseUser.email || null,
      },
      shop: data?.[0] ?? null,
    },
    requestId: req.requestId,
  });
};

export const patchMe = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const supabaseUser = req.supabaseUser;
  if (!supabaseUser?.id) {
    return sendJsonError(res, 401, 'UNAUTHENTICATED', 'Sign in required', { requestId: req.requestId });
  }

  const body = req.body || {};
  const language = body.language;
  if (language !== undefined && !isValidLanguage(language)) {
    return sendJsonError(res, 400, 'INVALID_LANGUAGE', 'language must be gu, en, or hi', { requestId: req.requestId });
  }

  const updates = {};
  if (body.name !== undefined) updates.name = String(body.name || '').trim();
  if (body.ownerName !== undefined || body.owner_name !== undefined) {
    const val = body.ownerName ?? body.owner_name;
    updates.owner_name = val ? String(val).trim() : null;
  }
  if (language !== undefined) updates.language = language;
  if (body.phone !== undefined) updates.phone = body.phone ? String(body.phone).trim() : null;
  if (body.address !== undefined) updates.address = body.address ? String(body.address).trim() : null;
  if (body.upiId !== undefined || body.upi_id !== undefined) {
    const val = body.upiId ?? body.upi_id;
    updates.upi_id = val ? String(val).trim() : null;
  }
  if (body.logoPath !== undefined || body.logo_path !== undefined) {
    const val = body.logoPath ?? body.logo_path;
    updates.logo_path = val ? String(val).trim() : null;
  }
  const capacity = body.dailyCapacity ?? body.daily_capacity;
  if (capacity !== undefined) {
    if (!Number.isInteger(Number(capacity)) || Number(capacity) <= 0) {
      return sendJsonError(res, 400, 'INVALID_DAILY_CAPACITY', 'dailyCapacity must be a positive integer', { requestId: req.requestId });
    }
    updates.daily_capacity = Number(capacity);
  }
  if (body.cancelDeletion === true) {
    updates.purge_after_at = null;
  }

  const shop = await getShop(client);
  if (Object.keys(updates).length === 0) {
    return res.json({ data: { shop }, requestId: req.requestId });
  }

  const updated = await client.from('shops').update(updates).eq('id', shop.id).select().single();
  if (updated.error) throw updated.error;

  return res.json({ data: { shop: updated.data }, requestId: req.requestId });
};

export const cancelAccountDeletion = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const shop = await getShop(client);
  const { data, error } = await client
    .from('shops')
    .update({ purge_after_at: null })
    .eq('id', shop.id)
    .select()
    .single();
  if (error) throw error;
  return res.json({ data: { shop: data }, requestId: req.requestId });
};

export default { bootstrapMe, getMe, patchMe, cancelAccountDeletion };
