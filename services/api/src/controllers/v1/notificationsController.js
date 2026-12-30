import { getClient, getShop } from './_common.js';
import { sendJsonError } from '../../config/apiError.js';

export const listNotifications = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const limit = Math.min(Math.max(Number(req.query.limit) || 50, 1), 200);

  const { data, error } = await client
    .from('notifications')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('created_at', { ascending: false })
    .limit(limit);
  if (error) throw error;

  const rows = data || [];
  const unreadCount = rows.filter((n) => !n.read_at).length;

  return res.json({
    data: { notifications: rows, unreadCount },
    requestId: req.requestId,
  });
};

export const markAllRead = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const now = new Date().toISOString();

  const { data, error } = await client
    .from('notifications')
    .update({ read_at: now })
    .eq('shop_id', shop.id)
    .is('read_at', null)
    .is('deleted_at', null)
    .select('id');
  if (error) throw error;

  return res.json({
    data: { markedCount: (data || []).length, readAt: now },
    requestId: req.requestId,
  });
};

export const markOneRead = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { id } = req.params;
  const now = new Date().toISOString();

  const { data, error } = await client
    .from('notifications')
    .update({ read_at: now })
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .select()
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    return sendJsonError(res, 404, 'NOTIFICATION_NOT_FOUND', 'Notification not found', { requestId: req.requestId });
  }

  return res.json({ data: { notification: data }, requestId: req.requestId });
};

export const registerDeviceToken = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const token = String(req.body?.token || '').trim();
  const platform = ['android', 'ios', 'web'].includes(req.body?.platform) ? req.body.platform : 'android';

  if (!token) {
    return sendJsonError(res, 400, 'TOKEN_REQUIRED', 'Device push token is required', { requestId: req.requestId });
  }

  const { data, error } = await client
    .from('device_tokens')
    .upsert(
      {
        shop_id: shop.id,
        user_id: req.user.supabaseId,
        token,
        platform,
        last_seen_at: new Date().toISOString(),
      },
      { onConflict: 'user_id,token' },
    )
    .select()
    .single();
  if (error) throw error;

  return res.status(201).json({ data: { deviceToken: data }, requestId: req.requestId });
};

export const deleteDeviceToken = async (req, res) => {
  const client = getClient(req);
  const token = decodeURIComponent(String(req.params.token || '')).trim();
  if (!token) {
    return sendJsonError(res, 400, 'TOKEN_REQUIRED', 'Device token is required', { requestId: req.requestId });
  }

  const { error } = await client
    .from('device_tokens')
    .delete()
    .eq('user_id', req.user.supabaseId)
    .eq('token', token);
  if (error) throw error;

  return res.json({ data: { deleted: true }, requestId: req.requestId });
};

export default {
  listNotifications,
  markAllRead,
  markOneRead,
  registerDeviceToken,
  deleteDeviceToken,
};
