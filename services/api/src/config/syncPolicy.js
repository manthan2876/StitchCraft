const PROTECTED_FIELDS = new Set([
  'shop_id',
  'shopId',
  'version',
  'seq',
  'created_at',
  'createdAt',
  'updated_at',
  'updatedAt',
  'owner_id',
  'ownerId',
  'last_order_no',
  'change_seq',
  'order_no',
  'delivered_at',
]);

// Parent-first upload priority matching v3 foreign keys.
export const ENTITY_PRIORITY = {
  shops: 1,
  households: 2,
  customers: 3,
  garment_types: 4,
  measurements: 4,
  orders: 5,
  garments: 6,
  payments: 7,
};

export const V3_ENTITIES = Object.keys(ENTITY_PRIORITY);

export const ENTITY_SET = new Set(V3_ENTITIES);

export const SYNC_POLICIES = {
  shops: 'lww',
  households: 'lww',
  customers: 'lww',
  garment_types: 'lww',
  measurements: 'key_merge',
  orders: 'version_check',
  garments: 'version_check',
  payments: 'append_only',
};

const clone = (input, seen = new WeakSet()) => {
  if (input === null || typeof input !== 'object') return input;
  if (seen.has(input)) return undefined;
  seen.add(input);

  if (Array.isArray(input)) {
    return input.map((item) => clone(item, seen)).filter((item) => item !== undefined);
  }

  const result = {};
  for (const [key, item] of Object.entries(input)) {
    if (PROTECTED_FIELDS.has(key)) continue;
    const cloned = clone(item, seen);
    if (cloned !== undefined) result[key] = cloned;
  }
  return result;
};

export const sanitizeSyncPayload = (payload) => {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return {};
  return clone(payload);
};

export const sortMutationsParentFirst = (mutations = []) => (
  [...mutations].sort((a, b) => {
    const pA = ENTITY_PRIORITY[String(a.entity || a.entityType || a.entity_type || '').toLowerCase()] ?? 99;
    const pB = ENTITY_PRIORITY[String(b.entity || b.entityType || b.entity_type || '').toLowerCase()] ?? 99;
    if (pA !== pB) return pA - pB;
    return String(a.createdAt || a.created_at || '').localeCompare(String(b.createdAt || b.created_at || ''));
  })
);

export default {
  PROTECTED_FIELDS,
  ENTITY_PRIORITY,
  V3_ENTITIES,
  ENTITY_SET,
  SYNC_POLICIES,
  sanitizeSyncPayload,
  sortMutationsParentFirst,
};
