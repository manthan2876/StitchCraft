import { createPerUserClient } from '../../config/supabase.js';

export const getClient = (req) => createPerUserClient(req.supabaseToken);

export const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw error;
  const shop = data?.[0];
  if (!shop) {
    const error = new Error('No shop is associated with this account');
    error.statusCode = 404;
    error.code = 'NO_SHOP';
    throw error;
  }
  return shop;
};

export const getOrder = async (client, shopId, orderId) => {
  const { data, error } = await client
    .from('orders')
    .select('*')
    .eq('id', orderId)
    .eq('shop_id', shopId)
    .maybeSingle();
  if (error) throw error;
  return data;
};

export const notFound = (message, code = 'NOT_FOUND') => {
  const error = new Error(message);
  error.statusCode = 404;
  error.code = code;
  return error;
};

export const sendStale = (res, req, code, message, serverRow) => (
  res.status(409).json({
    error: {
      code,
      message,
      serverRow,
      details: [],
      requestId: req.requestId,
    },
  })
);
