const PROTECTED_FIELDS = new Set([
  '_id',
  'shopId',
  'shop_id',
  'version',
  'seq',
  'createdAt',
  'created_at',
  'updatedAt',
  'updated_at',
  'deletedAt',
  'deleted_at',
  'legacyId',
  'legacy_id',
  'ownerId',
  'owner_id',
  'supabaseId',
  'supabase_id',
  'role',
  'delegatedToShopId',
  'delegated_to_shop_id',
]);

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
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return payload;
  return clone(payload);
};

export const assertShopUpdateAllowed = (user) => {
  const role = String(user?.role || '').toLowerCase();
  if (role !== 'owner') {
    const error = new Error('Only the shop owner can update shop settings');
    error.statusCode = 403;
    error.code = 'SHOP_UPDATE_FORBIDDEN';
    throw error;
  }
};

export const isShopUpdateAllowed = (user) => String(user?.role || '').toLowerCase() === 'owner';

export default {
  PROTECTED_FIELDS,
  sanitizeSyncPayload,
  assertShopUpdateAllowed,
  isShopUpdateAllowed,
};
