import { createPerUserClient } from '../../config/supabase.js';
import {
  ENTITY_SET,
  sanitizeSyncPayload,
  sortMutationsParentFirst,
} from '../../config/syncPolicy.js';
import { apiError, isUuid } from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

const SYNC_PULL_TABLES = [
  'households',
  'customers',
  'garment_types',
  'measurements',
  'orders',
  'garments',
  'payments',
];

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw apiError('SHOP_LOOKUP_FAILED', error.message, { status: 500 });
  const shop = data?.[0];
  if (!shop) throw apiError('NO_SHOP', 'No shop is associated with this account', { status: 404 });
  return shop;
};

export const pushMutations = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { mutations } = req.body || {};

  if (!Array.isArray(mutations) || mutations.length === 0) {
    return sendJsonError(res, 400, 'MISSING_MUTATIONS', 'mutations array is required', { requestId: req.requestId });
  }
  if (mutations.length > 50) {
    return sendJsonError(res, 400, 'BATCH_TOO_LARGE', 'A sync push may contain at most 50 mutations', { requestId: req.requestId });
  }

  // Enforce strict parent-first ordering even if the client sent out of order.
  const ordered = sortMutationsParentFirst(mutations);
  const results = [];

  for (const m of ordered) {
    const mutationId = m.mutationId || m.clientMutationId || m.mutation_id;
    const entity = String(m.entity || m.entityType || m.entity_type || '').toLowerCase().trim();
    const op = String(m.op || m.operation || m.action || 'create').toLowerCase().trim();
    const entityId = m.entityId || m.entity_id || m.recordId || null;
    const baseVersion = m.baseVersion ?? m.base_version ?? null;
    const payload = sanitizeSyncPayload(m.payload || {});

    if (!mutationId || !isUuid(mutationId) || !ENTITY_SET.has(entity)) {
      results.push({
        mutationId,
        entity,
        entityId,
        status: 'rejected',
        code: 'INVALID_MUTATION',
        error: 'Valid UUID mutationId and supported v3 entity are required',
      });
      continue;
    }

    if (entity !== 'shops' && (!entityId || !isUuid(entityId))) {
      results.push({
        mutationId,
        entity,
        entityId,
        status: 'rejected',
        code: 'INVALID_ENTITY_ID',
        error: 'Valid client UUID entityId is required',
      });
      continue;
    }

    const { data, error } = await client.rpc('apply_sync_mutation', {
      p_mutation_id: mutationId,
      p_entity_type: entity,
      p_operation: op,
      p_entity_id: entityId,
      p_payload: payload,
      p_base_version: Number.isInteger(baseVersion) ? baseVersion : null,
    });

    if (error) {
      results.push({
        mutationId,
        entity,
        entityId,
        status: 'rejected',
        code: error.code || 'APPLY_FAILED',
        error: error.message,
      });
      continue;
    }

    if (data?.status === 'stale') {
      results.push({
        mutationId,
        entity,
        entityId,
        status: 'stale',
        code: data.code || 'STALE_VERSION',
        message: data.message || 'This record changed, please review',
        serverRow: data.server_row || null,
      });
      continue;
    }

    results.push({
      mutationId,
      entity,
      entityId: data?.entity_id || entityId,
      status: data?.status || 'applied',
      row: data?.row || null,
    });
  }

  return res.json({ data: { results }, requestId: req.requestId });
};

export const listChanges = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const since = Number(req.query.since) || 0;
  const limit = Math.min(Math.max(Number(req.query.limit) || 500, 1), 1000);
  const shop = await getShop(client);

  const changes = [];
  for (const table of SYNC_PULL_TABLES) {
    const { data, error } = await client
      .from(table)
      .select('*')
      .eq('shop_id', shop.id)
      .gt('seq', since)
      .order('seq', { ascending: true })
      .limit(limit + 1);
    if (error) throw apiError('SYNC_CHANGES_FAILED', error.message, { status: 500 });

    for (const row of data || []) {
      changes.push({
        entity: table,
        entityId: row.id,
        op: row.deleted_at ? 'delete' : 'upsert',
        seq: row.seq,
        deletedAt: row.deleted_at || null,
        row,
      });
    }
  }

  changes.sort((a, b) => a.seq - b.seq);
  const page = changes.slice(0, limit);
  const nextSeq = page.length > 0 ? page[page.length - 1].seq : Number(shop.change_seq ?? since);

  return res.json({
    data: {
      changes: page,
      shop,
      nextSeq,
      hasMore: changes.length > limit,
    },
    requestId: req.requestId,
  });
};

export default { pushMutations, listChanges };
