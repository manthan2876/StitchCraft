import { getClient, getShop } from './_common.js';
import { supabase as supabaseAdmin } from '../../config/supabase.js';

const TABLES = [
  'households',
  'garment_catalog',
  'customers',
  'orders',
  'garments',
  'measurements',
  'garment_photos',
  'payments',
  'share_links',
];

export const exportAccount = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const result = {};

  for (const table of TABLES) {
    const { data, error } = await client.from(table).select('*').eq('shop_id', shop.id);
    if (error) throw error;
    result[table] = data || [];
  }

  return res.json({ data: { shop, exportedAt: new Date().toISOString(), ...result }, requestId: req.requestId });
};

export const deleteAccount = async (req, res) => {
  const body = req.body || {};
  if (body.confirm !== 'DELETE') {
    return res.status(400).json({ error: { code: 'CONFIRM_REQUIRED', message: 'Send confirm=DELETE to delete this account', details: [], requestId: req.requestId } });
  }

  const { error } = await supabaseAdmin.auth.admin.deleteUser(req.user.supabaseId);
  if (error) throw error;

  return res.json({ data: { deleted: true }, requestId: req.requestId });
};

export default { exportAccount, deleteAccount };