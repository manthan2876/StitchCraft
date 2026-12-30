import { createPerUserClient } from '../../config/supabase.js';
import { supabase } from '../../config/supabase.js';
import { sendJsonError } from '../../config/apiError.js';
import { MAX_FILE_SIZE_BYTES, validateMimeType } from '../../controllers/uploadController.js';

const getShop = async (client) => {
  const { data, error } = await client.from('shops').select('*').limit(1);
  if (error) throw new Error(error.message);
  const shop = data?.[0];
  if (!shop) throw new Error('No shop is associated with this account');
  return shop;
};

const PHOTO_BUCKET = process.env.PHOTO_UPLOAD_BUCKET || 'maap-images';

export const getPhotoUrl = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const photo = await client
    .from('garment_photos')
    .select('storage_path,kind')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (photo.error) throw new Error(photo.error.message);
  if (!photo.data) {
    return res.status(404).json({ error: { code: 'PHOTO_NOT_FOUND', message: 'Photo not found', details: [], requestId: req.requestId } });
  }

  const { data, error } = await supabase.storage.from(PHOTO_BUCKET).createSignedUrl(photo.data.storage_path, 900);
  if (error) throw new Error(error.message);
  return res.json({ data: { signedUrl: data.signedUrl, expiresIn: 900, kind: photo.data.kind }, requestId: req.requestId });
};

export const attachPhoto = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const shop = await getShop(client);
  const { path: storagePath, kind } = req.body || {};

  if (!storagePath || !kind) {
    return sendJsonError(res, 400, 'INVALID_PHOTO', 'path and kind are required', { requestId: req.requestId });
  }
  if (!['cloth', 'sample', 'design'].includes(kind)) {
    return sendJsonError(res, 400, 'INVALID_KIND', 'kind must be cloth, sample or design', { requestId: req.requestId });
  }
  if (typeof storagePath !== 'string' || !storagePath.startsWith(`${shop.id}/`) || storagePath.includes('..')) {
    return sendJsonError(res, 403, 'FORBIDDEN_PATH', 'Photo path must belong to this shop', { requestId: req.requestId });
  }

  const { data: garment, error: garmentError } = await client
    .from('garments')
    .select('id')
    .eq('id', req.params.id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (garmentError) throw new Error(garmentError.message);
  if (!garment) {
    return sendJsonError(res, 404, 'GARMENT_NOT_FOUND', 'Garment not found', { requestId: req.requestId });
  }

  const { data: object, error: objectError } = await supabase.storage.from(PHOTO_BUCKET).info(storagePath);
  if (objectError) {
    return sendJsonError(res, 400, 'UPLOAD_NOT_FOUND', 'The uploaded file was not found', { requestId: req.requestId });
  }
  const size = Number(object?.metadata?.size ?? object?.size ?? 0);
  if (!Number.isFinite(size) || size <= 0 || size > MAX_FILE_SIZE_BYTES) {
    return sendJsonError(res, 413, 'FILE_TOO_LARGE', 'Photo must be between 1 byte and 10MB', { requestId: req.requestId });
  }

  const mime = object?.metadata?.contentType;
  if (mime && !validateMimeType(mime)) {
    return sendJsonError(res, 415, 'UNSUPPORTED_MIME', 'Unsupported photo MIME type', { requestId: req.requestId });
  }

  const { data: photo, error: insertError } = await client
    .from('garment_photos')
    .insert({ shop_id: shop.id, garment_id: garment.id, kind, storage_path: storagePath })
    .select()
    .single();
  if (insertError) throw new Error(insertError.message);

  return res.status(201).json({ data: { photo }, requestId: req.requestId });
};

export const deletePhoto = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const photo = await client
    .from('garment_photos')
    .select('id,storage_path')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .maybeSingle();
  if (photo.error) throw new Error(photo.error.message);
  if (!photo.data) {
    return res.status(404).json({ error: { code: 'PHOTO_NOT_FOUND', message: 'Photo not found', details: [], requestId: req.requestId } });
  }

  // Soft-delete row first so bump_seq triggers and other devices pull the tombstone via /v1/sync/changes.
  const { error: softDeleteError } = await client
    .from('garment_photos')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', id)
    .eq('shop_id', shop.id);
  if (softDeleteError) throw new Error(softDeleteError.message);

  // Best-effort storage cleanup after tombstone is persisted.
  const { error: storageError } = await supabase.storage.from(PHOTO_BUCKET).remove([photo.data.storage_path]);
  if (storageError) {
    console.warn('[photos/delete] storage cleanup failed:', { id, path: photo.data.storage_path, message: storageError.message });
  }

  return res.json({ data: { message: 'Photo removed', deleted: true }, requestId: req.requestId });
};

export default { getPhotoUrl, deletePhoto, attachPhoto };
