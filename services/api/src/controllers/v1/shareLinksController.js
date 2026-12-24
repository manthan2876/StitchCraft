import crypto from 'node:crypto';
import { getClient, getShop, getOrder } from './_common.js';

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');
const ttlDays = Math.max(Number(process.env.SHARE_LINK_TTL_DAYS) || 7, 1);

export const createShareLink = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const order = await getOrder(client, shop.id, req.params.id);
  if (!order) {
    return res.status(404).json({ error: { code: 'ORDER_NOT_FOUND', message: 'Order not found', details: [], requestId: req.requestId } });
  }

  const token = crypto.randomBytes(32).toString('base64url');
  const expiresAt = new Date(Date.now() + ttlDays * 24 * 60 * 60 * 1000).toISOString();
  const { data, error } = await client.from('share_links').insert({
    shop_id: shop.id,
    order_id: order.id,
    token_hash: sha256(token),
    expires_at: expiresAt,
  }).select().single();
  if (error) throw error;

  return res.status(201).json({
    data: { shareLink: data, token, url: `${process.env.PUBLIC_WEB_URL || ''}/invoice/${token}` },
    requestId: req.requestId,
  });
};

export const revokeShareLink = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { data, error } = await client
    .from('share_links')
    .update({ revoked_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .select()
    .single();
  if (error || !data) {
    return res.status(404).json({ error: { code: 'SHARE_LINK_NOT_FOUND', message: 'Share link not found', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { shareLink: data }, requestId: req.requestId });
};

export const revokeOrderShareLink = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const order = await getOrder(client, shop.id, req.params.id);
  if (!order) {
    return res.status(404).json({ error: { code: 'ORDER_NOT_FOUND', message: 'Order not found', details: [], requestId: req.requestId } });
  }

  const { data: link, error: linkError } = await client
    .from('share_links')
    .select('id')
    .eq('shop_id', shop.id)
    .eq('order_id', order.id)
    .is('revoked_at', null)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (linkError) throw linkError;
  if (!link) {
    return res.status(404).json({ error: { code: 'SHARE_LINK_NOT_FOUND', message: 'No active share link for this order', details: [], requestId: req.requestId } });
  }

  const { data, error } = await client
    .from('share_links')
    .update({ revoked_at: new Date().toISOString() })
    .eq('id', link.id)
    .eq('shop_id', shop.id)
    .select()
    .single();
  if (error || !data) {
    return res.status(404).json({ error: { code: 'SHARE_LINK_NOT_FOUND', message: 'Share link not found', details: [], requestId: req.requestId } });
  }

  return res.json({ data: { shareLink: data }, requestId: req.requestId });
};

export default { createShareLink, revokeShareLink, revokeOrderShareLink };