import crypto from 'node:crypto';
import { getClient, getShop, getOrder } from './_common.js';

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');
const ttlDays = Math.max(Number(process.env.SHARE_LINK_TTL_DAYS) || 7, 1);

export const createShareLink = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const order = await getOrder(client, shop.id, req.params.id);
  if (!order || order.deleted_at) {
    return res.status(404).json({ error: { code: 'ORDER_NOT_FOUND', message: 'Order not found', details: [], requestId: req.requestId } });
  }

  const token = crypto.randomBytes(32).toString('base64url');
  const expiresAt = new Date(Date.now() + ttlDays * 24 * 60 * 60 * 1000).toISOString();

  const { data, error } = await client
    .from('orders')
    .update({
      share_token_hash: sha256(token),
      share_expires_at: expiresAt,
    })
    .eq('id', order.id)
    .eq('shop_id', shop.id)
    .select('id,share_expires_at')
    .single();
  if (error) throw error;

  return res.status(201).json({
    data: {
      orderId: data.id,
      expiresAt: data.share_expires_at,
      token,
      url: `${process.env.PUBLIC_WEB_URL || ''}/invoice/${token}`,
    },
    requestId: req.requestId,
  });
};

export const revokeOrderShareLink = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const order = await getOrder(client, shop.id, req.params.id);
  if (!order || order.deleted_at) {
    return res.status(404).json({ error: { code: 'ORDER_NOT_FOUND', message: 'Order not found', details: [], requestId: req.requestId } });
  }

  const { error } = await client
    .from('orders')
    .update({
      share_token_hash: null,
      share_expires_at: null,
    })
    .eq('id', order.id)
    .eq('shop_id', shop.id);
  if (error) throw error;

  return res.json({ data: { revoked: true, orderId: order.id }, requestId: req.requestId });
};

export default { createShareLink, revokeOrderShareLink };
