import { getClient, getShop } from './_common.js';
import { supabase } from '../../config/supabase.js';
import { isNonNegativePaise } from '../../config/validation.js';

const PHOTO_BUCKET = process.env.PHOTO_UPLOAD_BUCKET || 'maap-images';

const attachSignedSampleUrls = async (rows) => {
  return Promise.all(
    (rows || []).map(async (item) => {
      if (!item.sample_image_path) return { ...item, sample_image_url: null };
      const { data, error } = await supabase.storage
        .from(PHOTO_BUCKET)
        .createSignedUrl(item.sample_image_path, 900);
      return { ...item, sample_image_url: error ? null : (data?.signedUrl || null) };
    }),
  );
};

const normalizeFields = (fields) => {
  if (!Array.isArray(fields)) return [];
  return Array.from(
    new Set(
      fields
        .map((f) => String(f ?? '').trim())
        .filter((f) => f.length > 0 && f.length <= 40),
    ),
  );
};

export const listCatalog = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);

  const { data, error } = await client
    .from('garment_catalog')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .order('name', { ascending: true });
  if (error) throw error;

  const items = await attachSignedSampleUrls(data || []);
  return res.json({ data: { items }, requestId: req.requestId });
};

export const createCatalogItem = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};
  const name = String(body.name ?? '').trim();
  const defaultPricePaise = Number(body.defaultPricePaise ?? body.default_price_paise ?? 0);
  const measurementFields = normalizeFields(body.measurementFields ?? body.measurement_fields ?? []);
  const sampleImagePath = body.sampleImagePath ?? body.sample_image_path ?? null;

  if (!name) {
    return res.status(400).json({
      error: { code: 'INVALID_NAME', message: 'Garment name is required', details: [], requestId: req.requestId },
    });
  }
  if (!isNonNegativePaise(defaultPricePaise)) {
    return res.status(400).json({
      error: { code: 'INVALID_PRICE', message: 'defaultPricePaise must be a non-negative integer', details: [], requestId: req.requestId },
    });
  }

  const { data, error } = await client
    .from('garment_catalog')
    .insert({
      shop_id: shop.id,
      name,
      default_price_paise: defaultPricePaise,
      measurement_fields: measurementFields,
      sample_image_path: sampleImagePath || null,
    })
    .select()
    .single();
  if (error) {
    const status = /duplicate|unique/i.test(error.message || '') ? 409 : 400;
    return res.status(status).json({
      error: { code: 'CATALOG_CREATE_FAILED', message: error.message, details: [], requestId: req.requestId },
    });
  }

  return res.status(201).json({ data: { item: data }, requestId: req.requestId });
};

export const patchCatalogItem = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  if (!Number.isInteger(body.version)) {
    return res.status(400).json({
      error: { code: 'MISSING_VERSION', message: 'version is required', details: [], requestId: req.requestId },
    });
  }

  const update = {};
  if (body.name !== undefined) {
    const name = String(body.name).trim();
    if (!name) {
      return res.status(400).json({
        error: { code: 'INVALID_NAME', message: 'Garment name cannot be empty', details: [], requestId: req.requestId },
      });
    }
    update.name = name;
  }
  if (body.defaultPricePaise !== undefined || body.default_price_paise !== undefined) {
    const price = Number(body.defaultPricePaise ?? body.default_price_paise);
    if (!isNonNegativePaise(price)) {
      return res.status(400).json({
        error: { code: 'INVALID_PRICE', message: 'defaultPricePaise must be a non-negative integer', details: [], requestId: req.requestId },
      });
    }
    update.default_price_paise = price;
  }
  if (body.measurementFields !== undefined || body.measurement_fields !== undefined) {
    update.measurement_fields = normalizeFields(body.measurementFields ?? body.measurement_fields);
  }
  if (body.sampleImagePath !== undefined || body.sample_image_path !== undefined) {
    update.sample_image_path = body.sampleImagePath ?? body.sample_image_path ?? null;
  }
  if (Object.keys(update).length === 0) {
    return res.status(400).json({
      error: { code: 'NO_FIELDS', message: 'No updatable fields provided', details: [], requestId: req.requestId },
    });
  }

  const { data, error } = await client
    .from('garment_catalog')
    .update(update)
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .eq('version', body.version)
    .is('deleted_at', null)
    .select()
    .single();
  if (error || !data) {
    return res.status(409).json({
      error: { code: 'VERSION_CONFLICT', message: 'Catalog item was modified by another device', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { item: data }, requestId: req.requestId });
};

export const deleteCatalogItem = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const body = req.body || {};

  let query = client
    .from('garment_catalog')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null);
  if (Number.isInteger(body.version)) query = query.eq('version', body.version);

  const { data, error } = await query.select().single();
  if (error || !data) {
    return res.status(404).json({
      error: { code: 'CATALOG_NOT_FOUND', message: 'Catalog item not found', details: [], requestId: req.requestId },
    });
  }

  return res.json({ data: { item: data }, requestId: req.requestId });
};

export default { listCatalog, createCatalogItem, patchCatalogItem, deleteCatalogItem };
