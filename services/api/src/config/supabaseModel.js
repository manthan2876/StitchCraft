import crypto from 'node:crypto';
import { supabase } from './supabase.js';
import { validateDocument } from '../utils/tableValidators.js';
import {
  recordQueryMetric,
  DEFAULT_MAX_QUERY_LIMIT,
} from '../services/queryMetrics.js';
import {
  isDualWriteEnabled,
  recordDualWrite,
  recordDualDelete,
} from '../services/dualWriteService.js';

const clone = (value, seen = new WeakSet()) => {
  if (value === null || typeof value !== 'object') return value;
  if (seen.has(value)) return null;
  seen.add(value);

  if (Array.isArray(value)) {
    return value.map((item) => clone(item, seen));
  }

  return Object.fromEntries(
    Object.entries(value)
      .filter(([, item]) => typeof item !== 'function')
      .map(([key, item]) => [key, clone(item, seen)]),
  );
};

const getValue = (document, path) => path.split('.').reduce(
  (value, key) => value?.[key],
  document,
);

const buildSafeRegex = (pattern, options) => {
  if (pattern instanceof RegExp) return pattern;
  if (typeof pattern !== 'string' || pattern.length > 200) return null;
  const flags = typeof options === 'string' && /^[gimsuy]*$/.test(options) ? options : '';
  try {
    return new RegExp(pattern, flags);
  } catch {
    return null;
  }
};

export const quotePostgrestValue = (value) => {
  const str = String(value ?? '');
  return `"${str.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`;
};

export const matches = (document, query = {}) => Object.entries(query).every(([key, expected]) => {
  if (key === '$or') return expected.some((condition) => matches(document, condition));
  const actual = key === '_id' ? (document._id ?? document.id) : getValue(document, key);

  if (expected instanceof RegExp) return expected.test(String(actual ?? ''));
  if (expected && typeof expected === 'object' && !Array.isArray(expected)) {
    return Object.entries(expected).every(([operator, value]) => {
      if (operator === '$in') return value.map(String).includes(String(actual));
      if (operator === '$ne') return String(actual) !== String(value);
      if (operator === '$gte') return actual >= value;
      if (operator === '$lte') return actual <= value;
      if (operator === '$gt') return actual > value;
      if (operator === '$lt') return actual < value;
      if (operator === '$regex') {
        const regex = buildSafeRegex(value, expected.$options);
        return regex ? regex.test(String(actual ?? '')) : false;
      }
      if (operator === '$options') return true;
      return false;
    });
  }
  return String(actual) === String(expected);
});

const applyUpdate = (document, update) => {
  const result = { ...document };
  if (update.$set) Object.assign(result, update.$set);
  if (update.$inc) {
    for (const [key, value] of Object.entries(update.$inc)) {
      result[key] = (Number(result[key]) || 0) + value;
    }
  }
  for (const [key, value] of Object.entries(update)) {
    if (!key.startsWith('$')) result[key] = value;
  }
  return result;
};

const referenceCollections = {
  shopId: 'shops',
  customer: 'customers',
  customerId: 'customers',
  assignedKarigar: 'karigars',
  assignedMachine: 'machines',
  asterInventoryItem: 'inventory',
  orderId: 'orders',
};

const populateReference = async (document, path) => {
  const collection = referenceCollections[path];
  const reference = document?.[path];
  if (!collection || !reference || typeof reference === 'object') return;

  const { data, error } = await supabase
    .from('app_records')
    .select('source_id,document,created_at,updated_at')
    .eq('collection', collection)
    .eq('source_id', String(reference))
    .maybeSingle();
  if (error) throw new Error(`Supabase ${collection} relation read failed: ${error.message}`);
  if (data) {
    document[path] = {
      ...data.document,
      _id: data.source_id,
      createdAt: data.created_at,
      updatedAt: data.updated_at,
    };
  }
};

class SupabaseQuery {
  constructor(executor, single = false) {
    this.executor = executor;
    this.single = single;
    this.projection = null;
    this.sortFields = null;
    this.limitCount = null;
    this.populateFields = [];
  }

  select(fields) {
    this.projection = fields;
    return this;
  }

  populate() {
    this.populateFields.push(...arguments);
    return this;
  }

  sort(fields) {
    this.sortFields = fields;
    return this;
  }

  limit(count) {
    this.limitCount = Math.max(0, Number(count) || 0);
    return this;
  }

  lean() {
    return this;
  }

  async then(resolve, reject) {
    try {
      let value = await this.executor();
      const values = Array.isArray(value) ? value : [value];
      if (this.sortFields && Array.isArray(value)) {
        const entries = Object.entries(this.sortFields);
        value.sort((left, right) => {
          for (const [field, direction] of entries) {
            const comparison = String(left?.[field] ?? '').localeCompare(
              String(right?.[field] ?? ''),
              undefined,
              { numeric: true },
            );
            if (comparison !== 0) return comparison * Number(direction);
          }
          // Deterministic secondary tie-breaker
          const leftId = String(left?._id ?? left?.id ?? '');
          const rightId = String(right?._id ?? right?.id ?? '');
          return leftId.localeCompare(rightId, undefined, { numeric: true });
        });
      }
      const effectiveLimit = this.limitCount !== null ? this.limitCount : (this.single ? 1 : DEFAULT_MAX_QUERY_LIMIT);
      if (effectiveLimit !== null && Array.isArray(value)) {
        value = value.slice(0, effectiveLimit);
      }
      if (this.populateFields.length) {
        for (const field of this.populateFields) {
          const path = typeof field === 'string' ? field : field.path;
          for (const item of values) {
            if (item) await populateReference(item, path);
          }
        }
      }
      if (this.projection && value) {
        const omit = this.projection.startsWith('-')
          ? this.projection.slice(1).split(' ')
          : [];
        if (this.single) {
          value = { ...value };
          omit.forEach((field) => delete value[field]);
        }
      }
      resolve(value);
    } catch (error) {
      reject(error);
    }
  }
}

export const createDocumentModel = (collection) => {
  const load = async (query = {}) => {
    const startTime = performance.now();
    const pushedFilters = {};
    let hasTenantPredicate = false;

    let builder = supabase
      .from('app_records')
      .select('source_id,document,created_at,updated_at')
      .eq('collection', collection);

    // Push down tenant boundaries & indexed predicates to Supabase PostgREST
    if (query?.shopId && typeof query.shopId === 'string') {
      builder = builder.filter('document->>shopId', 'eq', query.shopId);
      pushedFilters.shopId = query.shopId;
      hasTenantPredicate = true;
    } else if (query?.delegatedToShopId && typeof query.delegatedToShopId === 'string') {
      builder = builder.filter('document->>delegatedToShopId', 'eq', query.delegatedToShopId);
      pushedFilters.delegatedToShopId = query.delegatedToShopId;
      hasTenantPredicate = true;
    }

    if (query?._id) {
      if (typeof query._id === 'string') {
        builder = builder.eq('source_id', String(query._id));
        pushedFilters._id = query._id;
      } else if (query._id?.$in && Array.isArray(query._id.$in)) {
        builder = builder.in('source_id', query._id.$in.map(String));
        pushedFilters._id_in = query._id.$in.length;
      }
    }

    if (query?.orderId) {
      if (typeof query.orderId === 'string') {
        builder = builder.filter('document->>orderId', 'eq', query.orderId);
        pushedFilters.orderId = query.orderId;
      } else if (query.orderId?.$in && Array.isArray(query.orderId.$in)) {
        const safeIds = query.orderId.$in.map(quotePostgrestValue).join(',');
        builder = builder.filter('document->>orderId', 'in', `(${safeIds})`);
        pushedFilters.orderId_in = query.orderId.$in.length;
      }
    }

    if (query?.phone && typeof query.phone === 'string') {
      builder = builder.filter('document->>phone', 'eq', query.phone);
      pushedFilters.phone = query.phone;
    }

    if (query?.status && typeof query.status === 'string') {
      builder = builder.filter('document->>status', 'eq', query.status);
      pushedFilters.status = query.status;
    }

    // Push down $or when containing tenant predicates
    if (Array.isArray(query?.$or) && query.$or.length > 0) {
      const orParts = [];
      for (const cond of query.$or) {
        if (typeof cond.shopId === 'string' && cond.shopId) {
          orParts.push(`document->>shopId.eq.${quotePostgrestValue(cond.shopId)}`);
          hasTenantPredicate = true;
        } else if (typeof cond.delegatedToShopId === 'string' && cond.delegatedToShopId) {
          orParts.push(`document->>delegatedToShopId.eq.${quotePostgrestValue(cond.delegatedToShopId)}`);
          hasTenantPredicate = true;
        }
      }
      if (orParts.length > 0 && typeof builder.or === 'function') {
        try {
          builder = builder.or(orParts.join(','));
          pushedFilters.$or = orParts.join(',');
        } catch {
          // If mock or builder doesn't support or, fallback to in-memory filter
        }
      }
    }

    const { data, error } = await builder;
    if (error) throw new Error(`Supabase ${collection} read failed: ${error.message}`);

    const durationMs = performance.now() - startTime;
    const hydratedRows = (data ?? []).map(hydrate);

    recordQueryMetric({
      collection,
      operation: 'load',
      durationMs,
      resultCount: hydratedRows.length,
      pushedFilters,
      hasTenantPredicate,
    });

    return hydratedRows;
  };

  const persist = async (document, options = {}) => {
    const value = clone(document);
    const sourceId = String(value._id ?? crypto.randomUUID());
    if (collection === 'customers' && !value.customerId) {
      value.customerId = `CUST-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;
    }
    if (collection === 'orders' && !value.orderId) {
      value.orderId = `ORD-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;
    }
    if (['orders', 'customers', 'inventory', 'ledger_entries', 'payments'].includes(collection)) {
      if (value.version === undefined || value.version === null) {
        value.version = 1;
      }
    }
    delete value._id;
    delete value.createdAt;
    delete value.updatedAt;

    // Validate table/document schema rules
    validateDocument(collection, value);

    const payloadDoc = { ...value, _id: sourceId };
    let data;
    let error;

    if (options.expectedVersion !== undefined && options.expectedVersion !== null) {
      ({ data, error } = await supabase
        .from('app_records')
        .update({ document: payloadDoc })
        .eq('collection', collection)
        .eq('source_id', sourceId)
        .filter('document->>version', 'eq', String(options.expectedVersion))
        .select('source_id,document,created_at,updated_at')
        .maybeSingle());
      if (!error && !data) {
        const conflictErr = new Error(`Conflict: concurrent modification detected on ${collection}`);
        conflictErr.statusCode = 409;
        throw conflictErr;
      }
    } else {
      ({ data, error } = await supabase
        .from('app_records')
        .upsert({
          collection,
          source_id: sourceId,
          document: payloadDoc,
        }, { onConflict: 'collection,source_id' })
        .select('source_id,document,created_at,updated_at')
        .single());
    }
    if (error) throw new Error(`Supabase ${collection} write failed: ${error.message}`);

    const hydratedResult = hydrate(data);

    // If dual write is active, also persist to normalized domain table
    if (isDualWriteEnabled()) {
      await recordDualWrite(collection, { ...value, _id: sourceId });
    }

    return hydratedResult;
  };

  const hydrate = (row) => ({
    ...row.document,
    ...((['orders', 'customers', 'inventory', 'ledger_entries', 'payments'].includes(collection) || row.document?.version !== undefined)
      ? { version: row.document?.version ?? 1 }
      : {}),
    _id: row.source_id,
    ...(row.document.customerId ? { id: row.document.customerId } : {}),
    ...(row.document.orderId ? { id: row.document.orderId } : {}),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    toJSON() {
      return clone(this);
    },
    toObject() {
      return clone(this);
    },
    async populate(...fields) {
      for (const field of fields) {
        const path = typeof field === 'string' ? field : field.path;
        await populateReference(this, path);
      }
      return this;
    },
    save: async function save(options) { return persist(this, options); },
  });

  class Document {
    constructor(value = {}) {
      Object.assign(this, value);
      this._id ??= crypto.randomUUID();
    }

    async save(options) {
      return persist(this, options);
    }

    toJSON() {
      return clone(this);
    }

    toObject() {
      return clone(this);
    }

    async populate(...fields) {
      for (const field of fields) {
        const path = typeof field === 'string' ? field : field.path;
        await populateReference(this, path);
      }
      return this;
    }
  }

  Document.find = (query = {}) => new SupabaseQuery(async () => (
    (await load(query)).filter((document) => matches(document, query))
  ));
  Document.findOne = (query = {}) => new SupabaseQuery(async () => (
    (await load(query)).find((document) => matches(document, query)) ?? null
  ), true);
  Document.countDocuments = async (query = {}) => (
    (await load(query)).filter((document) => matches(document, query)).length
  );
  Document.findById = (id) => Document.findOne({ _id: id });
  Document.create = async (value) => persist(new Document(value));
  Document.findOneAndUpdate = (query, update, options = {}) => new SupabaseQuery(async () => {
    const existing = (await load(query)).find((document) => matches(document, query));
    if (!existing && !options.upsert) return null;
    return persist(new Document(applyUpdate(existing ?? {}, update)));
  }, true);
  Document.updateOne = async (query, update, options = {}) => {
    const existing = (await load(query)).find((document) => matches(document, query));
    if (!existing) {
      if (!options.upsert) return { matchedCount: 0, modifiedCount: 0, upsertedCount: 0 };
      const created = await persist(new Document(applyUpdate({}, update)));
      return { matchedCount: 0, modifiedCount: created ? 1 : 0, upsertedCount: created ? 1 : 0 };
    }
    const updated = await persist(new Document(applyUpdate(existing, update)));
    return { matchedCount: 1, modifiedCount: updated ? 1 : 0, upsertedCount: 0 };
  };
  Document.updateMany = async (query = {}, update = {}) => {
    const documents = (await load(query)).filter((document) => matches(document, query));
    let modifiedCount = 0;
    for (const document of documents) {
      if (await persist(new Document(applyUpdate(document, update)))) {
        modifiedCount++;
      }
    }
    return {
      matchedCount: documents.length,
      modifiedCount,
      upsertedCount: 0,
    };
  };
  Document.findByIdAndUpdate = (id, update, options) => (
    Document.findOneAndUpdate({ _id: id }, update, options)
  );
  Document.replaceOne = (query, replacement) => new SupabaseQuery(async () => {
    const existing = (await load(query)).find((document) => matches(document, query));
    if (!existing) return { matchedCount: 0, modifiedCount: 0 };
    const saved = await persist(new Document({ ...replacement, _id: existing._id }));
    return { matchedCount: 1, modifiedCount: saved ? 1 : 0 };
  }, true);
  Document.findByIdAndDelete = (id) => new SupabaseQuery(async () => {
    const existing = (await load({ _id: id })).find((document) => String(document._id) === String(id));
    if (!existing) return null;
    const { error } = await supabase.from('app_records')
      .delete().eq('collection', collection).eq('source_id', String(id));
    if (error) throw error;
    if (isDualWriteEnabled()) {
      await recordDualDelete(collection, id);
    }
    return existing;
  }, true);
  Document.deleteOne = async (query = {}) => {
    const existing = (await load(query)).find((document) => matches(document, query));
    if (!existing) return { deletedCount: 0 };
    const { error } = await supabase.from('app_records')
      .delete().eq('collection', collection).eq('source_id', String(existing._id));
    if (error) throw new Error(`Supabase ${collection} delete failed: ${error.message}`);
    if (isDualWriteEnabled() && existing._id) {
      await recordDualDelete(collection, existing._id);
    }
    return { deletedCount: 1 };
  };
  Document.deleteMany = async (query = {}) => {
    const documents = (await load(query)).filter((document) => matches(document, query));
    for (const document of documents) await Document.findByIdAndDelete(document._id);
    return { deletedCount: documents.length };
  };

  return Document;
};
