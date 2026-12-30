import { getClient, getShop } from './_common.js';

const EXPORT_TABLES = [
  'households',
  'customers',
  'garment_types',
  'measurements',
  'orders',
  'garments',
  'payments',
  'sync_mutations',
];

const GRACE_PERIOD_DAYS = 30;

export const exportAccount = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const result = {};

  for (const table of EXPORT_TABLES) {
    const { data, error } = await client.from(table).select('*').eq('shop_id', shop.id);
    if (error) throw error;
    result[table] = data || [];
  }

  return res.json({
    data: {
      schema: 'stitchcraft_v3',
      shop,
      exportedAt: new Date().toISOString(),
      ...result,
    },
    requestId: req.requestId,
  });
};

export const deleteAccount = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  if (body.confirm !== 'DELETE') {
    return res.status(400).json({
      error: {
        code: 'CONFIRM_REQUIRED',
        message: 'Send confirm=DELETE to schedule account deletion',
        details: [],
        requestId: req.requestId,
      },
    });
  }

  const shop = await getShop(client);
  const now = new Date();
  const purgeAfter = new Date(now.getTime() + GRACE_PERIOD_DAYS * 24 * 60 * 60 * 1000);

  // Soft 30-day grace period; cancellable on sign-in by clearing purge_after_at.
  const { error: shopError } = await client
    .from('shops')
    .update({ purge_after_at: purgeAfter.toISOString() })
    .eq('id', shop.id);
  if (shopError) throw shopError;

  // Revoke active share links on orders.
  await client
    .from('orders')
    .update({ share_token_hash: null, share_expires_at: null })
    .eq('shop_id', shop.id)
    .not('share_token_hash', 'is', null);

  return res.json({
    data: {
      deleted: true,
      gracePeriodDays: GRACE_PERIOD_DAYS,
      purgeAfterAt: purgeAfter.toISOString(),
    },
    requestId: req.requestId,
  });
};

export default { exportAccount, deleteAccount };
