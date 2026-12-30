import { createPerUserClient } from '../../config/supabase.js';
import { sanitizeSyncPayload, isShopUpdateAllowed } from '../../config/syncPolicy.js';
import { apiError } from '../../config/validation.js';
import { sendJsonError } from '../../config/apiError.js';

const ENTITY_TABLES = new Set([
  'households',
  'garment_catalog',
  'garments',
  'garment_photos',
  'orders',
  'customers',
  'measurements',
  'payments',
  'expenses',
]);
const ALLOWED_FIELDS = {
  households: ['family_name', 'phone', 'address', 'area'],
  garment_catalog: ['name', 'default_price_paise', 'measurement_fields', 'sample_image_path'],
  garments: [
    'order_id', 'tag_no', 'garment_type', 'due_date', 'status', 'urgent',
    'price_paise', 'lining_paise', 'has_sample', 'sample_returned_at', 'delivered_at',
    'alteration_count', 'notes',
  ],
  garment_photos: ['garment_id', 'kind', 'storage_path'],
  // total_paise is strictly server-derived from garment line items via DB trigger.
  orders: ['customer_id', 'notes', 'ordered_on', 'cancelled_at', 'cancel_resolution', 'cancel_note', 'order_number', 'tag_no', 'measurements_snapshot'],
  customers: ['household_id', 'name', 'phone', 'email', 'address', 'notes'],
  measurements: ['customer_id', 'garment_type', 'values', 'taken_on'],
  payments: ['order_id', 'kind', 'amount_paise', 'method', 'paid_at', 'idempotency_key'],
  expenses: ['title', 'category', 'amount_paise', 'spent_on', 'payment_method', 'notes'],
};

const restrictFields = (payload, fields) => {
  const result = {};
  for (const field of fields) {
    if (payload[field] !== undefined) result[field] = payload[field];
  }
  return result;
};

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw apiError('SHOP_LOOKUP_FAILED', error.message, 500);
  const shop = data?.[0];
  if (!shop) throw apiError('SHOP_NOT_FOUND', 'No shop is associated with this account', 404);
  return shop;
};

const fetchCurrent = async (client, entity, entityId, shopId) => {
  const { data } = await client.from(entity).select('*').eq('id', entityId).eq('shop_id', shopId).maybeSingle();
  return data || null;
};

export const pushMutations = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { mutations } = req.body || {};
  const shop = await getShop(client);
  if (!Array.isArray(mutations) || mutations.length === 0) {
    return sendJsonError(res, 400, 'MISSING_MUTATIONS', 'mutations array is required', { requestId: req.requestId });
  }
  if (mutations.length > 50) {
    return sendJsonError(res, 400, 'BATCH_TOO_LARGE', 'A sync push may contain at most 50 mutations', { requestId: req.requestId });
  }

  const results = [];
  for (const m of mutations) {
    const mutationId = m.mutationId || m.clientMutationId || m.id;
    const entity = m.entity || m.entityType || m.table;
    const op = (m.op || m.operation || m.action || 'create').toLowerCase();
    const entityId = m.entityId || m.recordId || m.id;
    const baseVersion = m.baseVersion ?? m.base_version;
    const payload = sanitizeSyncPayload(m.payload || {});

    if (!mutationId || !entity || !ENTITY_TABLES.has(entity)) {
      results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'INVALID_MUTATION', error: 'Invalid mutation entity or missing id' });
      continue;
    }
    if ((op === 'update' || op === 'delete') && !entityId) {
      results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'MISSING_ENTITY_ID', error: 'entityId is required for update/delete' });
      continue;
    }
    if ((op === 'update' || op === 'delete') && !Number.isInteger(baseVersion)) {
      results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'MISSING_BASE_VERSION', error: 'baseVersion is required for update/delete' });
      continue;
    }

    const fields = ALLOWED_FIELDS[entity];
    const fieldsPayload = restrictFields(payload, fields);

    try {
      const recorded = await client
        .from('sync_mutations')
        .insert({ shop_id: shop.id, mutation_id: String(mutationId), request_hash: JSON.stringify(fieldsPayload), response: null })
        .select('mutation_id')
        .single();
      if (recorded.error && recorded.error.message && /duplicate|unique/i.test(recorded.error.message)) {
        const { data: existingMut } = await client
          .from('sync_mutations')
          .select('response')
          .eq('shop_id', shop.id)
          .eq('mutation_id', String(mutationId))
          .maybeSingle();
        if (existingMut?.response?.applied === true) {
          // Verify target row still exists so we never falsely report success for missing rows.
          const resolvedId = existingMut.response.entityId || entityId;
          const currentRow = resolvedId ? await fetchCurrent(client, entity, resolvedId, shop.id) : null;
          if (op !== 'delete' && resolvedId && (!currentRow || currentRow.deleted_at)) {
            results.push({
              clientMutationId: mutationId,
              entity,
              entityId: resolvedId,
              status: 'rejected',
              code: 'ROW_NO_LONGER_EXISTS',
              error: 'Previously applied record no longer exists on server',
            });
            continue;
          }
          results.push({ clientMutationId: mutationId, entity, entityId: resolvedId, status: 'duplicate', code: 'DUPLICATE_MUTATION', error: 'Mutation already applied' });
          continue;
        }
        // Previous attempt did not succeed (response is null or rejected) — allow retry!
      } else if (recorded.error) {
        throw recorded.error;
      }
    } catch (recordError) {
      if (recordError.message && /duplicate|unique/i.test(recordError.message)) {
        const { data: existingMut } = await client
          .from('sync_mutations')
          .select('response')
          .eq('shop_id', shop.id)
          .eq('mutation_id', String(mutationId))
          .maybeSingle();
        if (existingMut?.response?.applied === true) {
          // Verify target row still exists so we never falsely report success for missing rows.
          const resolvedId = existingMut.response.entityId || entityId;
          const currentRow = resolvedId ? await fetchCurrent(client, entity, resolvedId, shop.id) : null;
          if (op !== 'delete' && resolvedId && (!currentRow || currentRow.deleted_at)) {
            results.push({
              clientMutationId: mutationId,
              entity,
              entityId: resolvedId,
              status: 'rejected',
              code: 'ROW_NO_LONGER_EXISTS',
              error: 'Previously applied record no longer exists on server',
            });
            continue;
          }
          results.push({ clientMutationId: mutationId, entity, entityId: resolvedId, status: 'duplicate', code: 'DUPLICATE_MUTATION', error: 'Mutation already applied' });
          continue;
        }
      } else {
        throw recordError;
      }
    }

    try {
      if (op === 'create') {
        if (entity === 'payments') {
          const { data: payData, error: payError } = await client.rpc('record_payment_atomic', {
            p_shop_id: shop.id,
            p_order_id: fieldsPayload.order_id,
            p_kind: fieldsPayload.kind || 'payment',
            p_amount_paise: Number(fieldsPayload.amount_paise),
            p_method: fieldsPayload.method || null,
            p_idempotency_key: fieldsPayload.idempotency_key || String(mutationId),
            p_payment_id: entityId || null,
            p_paid_at: fieldsPayload.paid_at || null,
          });
          if (payError) throw payError;
          const savedId = payData?.payment?.id || entityId;
          await client.from('sync_mutations').update({ response: { applied: true, entityId: savedId } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
          results.push({ clientMutationId: mutationId, entity, entityId: savedId, status: 'applied' });
          continue;
        }
        const insertPayload = {
          ...(entityId ? { id: entityId } : {}),
          shop_id: shop.id,
          ...fieldsPayload,
          // orders.total_paise is NOT NULL with no DB default; initialize to 0 and let
          // the garments_recalc_order_total trigger compute the real server-derived total.
          ...(entity === 'orders' ? { total_paise: 0 } : {}),
        };
        const created = await client.from(entity).insert(insertPayload).select().single();
        if (created.error) {
          if (/duplicate key value.*pkey/i.test(created.error.message || '')) {
            const current = entityId ? await fetchCurrent(client, entity, entityId, shop.id) : null;
            await client.from('sync_mutations').update({ response: { conflict: current, reason: 'ALREADY_EXISTS' } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
            results.push({
              clientMutationId: mutationId,
              entity,
              entityId,
              status: 'conflict',
              code: 'RECORD_ALREADY_EXISTS',
              error: 'Record already exists on server; resolve conflict instead of dropping local changes',
              serverRow: current,
            });
            continue;
          }
          throw created.error;
        }
        await client.from('sync_mutations').update({ response: { applied: true, entityId: created.data.id } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
        results.push({ clientMutationId: mutationId, entity, entityId: created.data.id, status: 'applied' });
      } else if (op === 'update') {
        const current = await fetchCurrent(client, entity, entityId, shop.id);
        if (!current) {
          await client.from('sync_mutations').update({ response: { rejected: 'NOT_FOUND' } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
          results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'NOT_FOUND', error: 'Record not found' });
          continue;
        }
        const updated = await client
          .from(entity)
          .update(fieldsPayload)
          .eq('id', entityId)
          .eq('shop_id', shop.id)
          .eq('version', baseVersion)
          .select()
          .single();
        if (updated.error || !updated.data) {
          await client.from('sync_mutations').update({ response: { conflict: current } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
          results.push({ clientMutationId: mutationId, entity, entityId, status: 'conflict', code: 'VERSION_CONFLICT', error: 'Record was modified by another device', serverRow: current });
          continue;
        }
        await client.from('sync_mutations').update({ response: { applied: true, entityId } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
        results.push({ clientMutationId: mutationId, entity, entityId, status: 'applied' });
      } else if (op === 'delete') {
        const current = await fetchCurrent(client, entity, entityId, shop.id);
        if (!current) {
          await client.from('sync_mutations').update({ response: { rejected: 'NOT_FOUND' } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
          results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'NOT_FOUND', error: 'Record not found' });
          continue;
        }
        const removed = await client
          .from(entity)
          .update({ deleted_at: new Date().toISOString() })
          .eq('id', entityId)
          .eq('shop_id', shop.id)
          .eq('version', baseVersion)
          .select()
          .single();
        if (removed.error || !removed.data) {
          await client.from('sync_mutations').update({ response: { conflict: current } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
          results.push({ clientMutationId: mutationId, entity, entityId, status: 'conflict', code: 'VERSION_CONFLICT', error: 'Record was modified by another device', serverRow: current });
          continue;
        }
        await client.from('sync_mutations').update({ response: { applied: true, entityId, op: 'delete' } }).eq('mutation_id', String(mutationId)).eq('shop_id', shop.id);
        results.push({ clientMutationId: mutationId, entity, entityId, status: 'applied' });
      } else {
        results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: 'INVALID_OPERATION', error: `Unsupported op ${op}` });
      }
    } catch (applyError) {
      console.error('[sync/push] apply failed:', { entity, op, entityId, message: applyError?.message, details: applyError?.details, code: applyError?.code });
      await client
        .from('sync_mutations')
        .update({ response: { rejected: applyError?.message || 'APPLY_FAILED', code: applyError?.code || null } })
        .eq('mutation_id', String(mutationId))
        .eq('shop_id', shop.id);
      results.push({ clientMutationId: mutationId, entity, entityId, status: 'rejected', code: applyError?.code || 'APPLY_FAILED', error: applyError.message });
    }
  }

  return res.json({ data: { results }, requestId: req.requestId });
};

export const listChanges = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const since = Number(req.query.since) || 0;
  const limit = Math.min(Math.max(Number(req.query.limit) || 500, 1), 1000);
  const shop = await getShop(client);

  const tables = [
    'households',
    'garment_catalog',
    'garments',
    'garment_photos',
    'orders',
    'customers',
    'measurements',
    'payments',
    'expenses',
  ];
  const changes = [];
  for (const table of tables) {
    const { data, error } = await client
      .from(table)
      .select('*')
      .eq('shop_id', shop.id)
      .gt('seq', since)
      .order('seq', { ascending: true })
      .limit(limit + 1);
    if (error) throw apiError('SYNC_CHANGES_FAILED', error.message, 500);
    for (const row of data || []) {
      changes.push({
        entity: table,
        entityId: row.id,
        op: row.deleted_at ? 'delete' : 'update',
        seq: row.seq,
        deletedAt: row.deleted_at,
        row,
      });
    }
  }

  changes.sort((a, b) => a.seq - b.seq);
  const page = changes.slice(0, limit);
  const nextSeq = page.length > 0 ? page[page.length - 1].seq : (shop.change_seq ?? since);
  return res.json({
    data: {
      changes: page,
      nextSeq,
      hasMore: changes.length > limit,
    },
    requestId: req.requestId,
  });
};

export default { pushMutations, listChanges };
