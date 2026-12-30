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
  'expenses',
  'share_links',
];

const GRACE_PERIOD_DAYS = 30;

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

export const importAccount = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};
  const dryRun = body.dryRun !== false;
  const strategy = body.onDuplicate === 'overwrite' ? 'overwrite' : 'skip';
  const payload = body.data && typeof body.data === 'object' ? body.data : body;

  const summary = {};
  const errors = [];

  for (const table of TABLES) {
    const rows = Array.isArray(payload[table]) ? payload[table] : [];
    if (rows.length === 0) {
      summary[table] = { incoming: 0, valid: 0, wouldInsert: 0, duplicates: 0 };
      continue;
    }

    const validRows = [];
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      if (!row || typeof row !== 'object' || !row.id) {
        errors.push({ table, index: i, message: 'Row must be an object with an id' });
        continue;
      }
      validRows.push({ ...row, shop_id: shop.id });
    }

    const ids = validRows.map((r) => r.id);
    const { data: existing, error: existingError } = await client
      .from(table)
      .select('id')
      .eq('shop_id', shop.id)
      .in('id', ids);
    if (existingError) throw existingError;

    const existingIds = new Set((existing || []).map((r) => r.id));
    const duplicates = validRows.filter((r) => existingIds.has(r.id));
    const toInsert = validRows.filter((r) => !existingIds.has(r.id));

    summary[table] = {
      incoming: rows.length,
      valid: validRows.length,
      wouldInsert: toInsert.length,
      duplicates: duplicates.length,
      strategy,
    };

    if (!dryRun) {
      if (toInsert.length > 0) {
        const { error: insertError } = await client.from(table).insert(toInsert);
        if (insertError) {
          errors.push({ table, message: insertError.message });
        }
      }
      if (strategy === 'overwrite' && duplicates.length > 0) {
        const { error: upsertError } = await client.from(table).upsert(duplicates, { onConflict: 'id' });
        if (upsertError) {
          errors.push({ table, message: upsertError.message });
        }
      }
    }
  }

  return res.status(dryRun ? 200 : 201).json({
    data: { dryRun, strategy, summary, errors },
    requestId: req.requestId,
  });
};

export const deleteAccount = async (req, res) => {
  const client = getClient(req);
  const body = req.body || {};
  if (body.confirm !== 'DELETE') {
    return res.status(400).json({ error: { code: 'CONFIRM_REQUIRED', message: 'Send confirm=DELETE to delete this account', details: [], requestId: req.requestId } });
  }

  const shop = await getShop(client);
  const now = new Date();
  const purgeAfter = new Date(now.getTime() + GRACE_PERIOD_DAYS * 24 * 60 * 60 * 1000);

  // 1. Mark shop for 30-day grace-period purge.
  const { error: shopError } = await client
    .from('shops')
    .update({
      deletion_requested_at: now.toISOString(),
      purge_after_at: purgeAfter.toISOString(),
    })
    .eq('id', shop.id);
  if (shopError) throw shopError;

  // 2. Immediately revoke all active public invoice links.
  await client
    .from('share_links')
    .update({ revoked_at: now.toISOString() })
    .eq('shop_id', shop.id)
    .is('revoked_at', null);

  // 3. Remove registered push tokens.
  await client.from('device_tokens').delete().eq('shop_id', shop.id);

  // 4. Lock Supabase Auth user immediately (purged permanently after 30 days by scheduled job).
  const { error: banError } = await supabaseAdmin.auth.admin.updateUserById(req.user.supabaseId, {
    ban_duration: '87600h',
  });
  if (banError) throw banError;

  return res.json({
    data: {
      deleted: true,
      gracePeriodDays: GRACE_PERIOD_DAYS,
      deletionRequestedAt: now.toISOString(),
      purgeAfterAt: purgeAfter.toISOString(),
    },
    requestId: req.requestId,
  });
};

export default { exportAccount, importAccount, deleteAccount };