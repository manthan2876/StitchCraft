import { createPerUserClient } from '../../config/supabase.js';
import { sendJsonError } from '../../config/apiError.js';
import { getShop } from './_common.js';

export const bootstrapMe = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const supabaseUser = req.supabaseUser;
  if (!supabaseUser?.id) {
    return sendJsonError(res, 401, 'UNAUTHENTICATED', 'Sign in required', { requestId: req.requestId });
  }

  const { shopName, language, phone, address, upiId, dailyCapacity } = req.body || {};
  if (!shopName || String(shopName).trim().length === 0) {
    return sendJsonError(res, 400, 'SHOP_NAME_REQUIRED', 'shopName is required', { requestId: req.requestId });
  }
  if (language !== undefined && !['gu', 'en', 'hi'].includes(language)) {
    return sendJsonError(res, 400, 'INVALID_LANGUAGE', 'language must be gu, en, or hi', { requestId: req.requestId });
  }

  // Upsert profile before creating shop so shops.owner_id -> profiles.id FK always passes.
  const profilePayload = {
    id: supabaseUser.id,
    display_name: req.body?.displayName || String(shopName).trim(),
    language: language || 'gu',
  };
  const upserted = await client.from('profiles').upsert(profilePayload, { onConflict: 'id' }).select().single();
  if (upserted.error) throw new Error(upserted.error.message);

  let shop;
  const existing = await client.from('shops').select('*').limit(1);
  if (existing.error) throw existing.error;
  shop = existing.data?.[0];
  if (!shop) {
    const created = await client
      .from('shops')
      .insert({
        owner_id: supabaseUser.id,
        name: String(shopName).trim(),
        phone: phone || null,
        address: address || null,
        upi_id: upiId || null,
        daily_capacity: Number.isInteger(dailyCapacity) && dailyCapacity > 0 ? dailyCapacity : 3,
      })
      .select()
      .single();
    if (created.error) throw new Error(created.error.message);
    shop = created.data;
  }

  const updates = {};
  if (typeof upiId === 'string') updates.upi_id = upiId || null;
  if (typeof phone === 'string') updates.phone = phone || null;
  if (typeof address === 'string') updates.address = address || null;
  if (Number.isInteger(dailyCapacity) && dailyCapacity > 0) updates.daily_capacity = dailyCapacity;
  if (Object.keys(updates).length > 0) {
    const updated = await client.from('shops').update(updates).eq('id', shop.id).select().single();
    if (updated.error) throw new Error(updated.error.message);
    shop = updated.data;
  }

  return res.json({
    data: { profile: upserted.data, shop },
    requestId: req.requestId,
  });
};

export const getMe = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const supabaseUser = req.supabaseUser;
  if (!supabaseUser?.id) {
    return sendJsonError(res, 401, 'UNAUTHENTICATED', 'Sign in required', { requestId: req.requestId });
  }

  const [shopResult, profileResult] = await Promise.all([
    client.from('shops').select('*').limit(1),
    client.from('profiles').select('*').eq('id', supabaseUser.id).maybeSingle(),
  ]);
  if (shopResult.error) throw shopResult.error;
  if (profileResult.error) throw profileResult.error;

  return res.json({
    data: {
      profile: profileResult.data ?? null,
      shop: shopResult.data?.[0] ?? null,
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

  const { language, upiId, dailyCapacity, name, phone, address } = req.body || {};
  if (language !== undefined && !['gu', 'en', 'hi'].includes(language)) {
    return sendJsonError(res, 400, 'INVALID_LANGUAGE', 'language must be gu, en, or hi', { requestId: req.requestId });
  }

  const shopUpdates = {};
  if (typeof name === 'string') shopUpdates.name = name || null;
  if (typeof phone === 'string') shopUpdates.phone = phone || null;
  if (typeof address === 'string') shopUpdates.address = address || null;
  if (typeof upiId === 'string') shopUpdates.upi_id = upiId || null;
  if (Number.isInteger(dailyCapacity) && dailyCapacity > 0) shopUpdates.daily_capacity = dailyCapacity;

  const profileUpdates = {};
  if (typeof language === 'string') profileUpdates.language = language;
  if (typeof name === 'string') profileUpdates.display_name = name || null;

  const shop = await getShop(client);
  if (Object.keys(shopUpdates).length > 0) {
    const updated = await client.from('shops').update(shopUpdates).eq('id', shop.id).select().single();
    if (updated.error) throw new Error(updated.error.message);
  }
  if (Object.keys(profileUpdates).length > 0) {
    const upserted = await client
      .from('profiles')
      .upsert({ id: supabaseUser.id, ...profileUpdates }, { onConflict: 'id' })
      .select()
      .single();
    if (upserted.error) throw new Error(upserted.error.message);
  }

  const refreshed = await client.from('shops').select('*').eq('id', shop.id).single();
  if (refreshed.error) throw refreshed.error;
  return res.json({ data: { shop: refreshed.data }, requestId: req.requestId });
};

export default { bootstrapMe, getMe, patchMe };
