import crypto from 'node:crypto';
import path from 'node:path';
import { supabase as supabaseAdmin } from '../config/supabase.js';

export const ALLOWED_BUCKETS = new Set(
  (process.env.UPLOAD_BUCKETS || 'profile-images,maap-images')
    .split(',')
    .map((bucket) => bucket.trim())
    .filter(Boolean),
);

// Valid v3 media folders corresponding directly to schema columns:
// - shops.logo_path -> 'shops'
// - garment_types.sample_image_path -> 'garment_types'
// - garments.{cloth_photo_path, sample_photo_path, design_photo_path} -> 'garments'
export const ALLOWED_ENTITY_FOLDERS = new Set(['shops', 'garment_types', 'garments']);

export const ALLOWED_MIME_TYPES = new Map([
  ['image/jpeg', '.jpg'],
  ['image/jpg', '.jpg'],
  ['image/png', '.png'],
  ['image/webp', '.webp'],
  ['image/heic', '.heic'],
  ['application/pdf', '.pdf'],
]);

export const MAX_FILE_SIZE_BYTES = 10 * 1024 * 1024; // 10MB

export const validateMimeType = (mimeType) => {
  if (!mimeType || typeof mimeType !== 'string') return null;
  return ALLOWED_MIME_TYPES.get(mimeType.trim().toLowerCase()) || null;
};

export const getOwnedPath = (shopId, fileName, mimeType, entityType) => {
  if (typeof shopId !== 'string' || !shopId.trim()) return null;

  let ext = validateMimeType(mimeType);
  if (!ext && fileName && typeof fileName === 'string') {
    const rawExt = path.extname(fileName).toLowerCase();
    if (['.jpg', '.jpeg', '.png', '.webp', '.heic', '.pdf'].includes(rawExt)) {
      ext = rawExt === '.jpeg' ? '.jpg' : rawExt;
    }
  }
  if (!ext) return null;

  const folder = String(entityType || 'garments').trim().toLowerCase();
  if (!ALLOWED_ENTITY_FOLDERS.has(folder)) return null;

  const randomFileName = `${crypto.randomUUID()}${ext}`;
  return {
    storagePath: `${shopId}/${folder}/${randomFileName}`,
    fileName: randomFileName,
  };
};

export const validateUploadRequest = ({ bucketName, mimeType, fileSize, shopId, entityType = 'garments' }) => {
  if (!shopId) {
    return { ok: false, message: 'No active shop associated with session' };
  }
  if (typeof bucketName !== 'string' || !ALLOWED_BUCKETS.has(bucketName)) {
    return { ok: false, message: 'Invalid upload destination bucket' };
  }
  if (!ALLOWED_ENTITY_FOLDERS.has(String(entityType || '').trim().toLowerCase())) {
    return { ok: false, message: 'entityType must be shops, garment_types, or garments' };
  }
  const numSize = Number(fileSize);
  if (!Number.isFinite(numSize) || numSize <= 0) {
    return { ok: false, message: 'File size is required and must be greater than zero' };
  }
  if (numSize > MAX_FILE_SIZE_BYTES) {
    return {
      ok: false,
      message: `File size exceeds the 10MB limit (provided: ${(numSize / (1024 * 1024)).toFixed(2)}MB)`,
    };
  }
  if (!validateMimeType(mimeType)) {
    return {
      ok: false,
      message: 'Valid MIME type is required. Allowed formats: JPEG, PNG, WebP, HEIC, and PDF.',
    };
  }
  return { ok: true };
};

export const getUploadUrl = async (req, res) => {
  try {
    const { bucketName, fileName, mimeType, fileSize, entityType = 'garments' } = req.body || {};
    const shopId = (req.shopId || req.user?.shopId)?.toString();

    const validation = validateUploadRequest({ bucketName, mimeType, fileSize, shopId, entityType });
    if (!validation.ok) {
      return res.status(400).json({ message: validation.message });
    }

    const pathData = getOwnedPath(shopId, fileName, mimeType, entityType);
    if (!pathData) {
      return res.status(400).json({
        message: 'Invalid upload destination or unsupported file extension',
      });
    }

    const { data, error } = await supabaseAdmin.storage
      .from(bucketName)
      .createSignedUploadUrl(pathData.storagePath);
    if (error) throw error;

    return res.json({
      ...data,
      path: pathData.storagePath,
      fileName: pathData.fileName,
      storagePath: pathData.storagePath,
    });
  } catch (err) {
    console.error('Get upload URL error:', err);
    return res.status(500).json({ message: err.message });
  }
};

export const getViewUrl = async (req, res) => {
  try {
    const bucket = req.params.bucket || req.query.bucket;
    const encodedPath = req.params.path || req.query.path;
    const shopId = req.user?.shopId?.toString();

    if (!shopId) {
      return res.status(401).json({ message: 'No active shop associated with session' });
    }
    if (!bucket || !ALLOWED_BUCKETS.has(bucket)) {
      return res.status(400).json({ message: 'Invalid or unauthorized bucket' });
    }

    let filePath;
    try {
      filePath = decodeURIComponent(encodedPath || '');
    } catch {
      return res.status(400).json({ message: 'Invalid file path' });
    }
    if (!filePath || filePath.length > 512 || filePath.includes('..')) {
      return res.status(400).json({ message: 'Invalid file path' });
    }

    if (!filePath.startsWith(`${shopId}/`)) {
      return res.status(403).json({
        message: 'Forbidden: cross-tenant access to media files is strictly prohibited',
      });
    }

    const { data, error } = await supabaseAdmin.storage
      .from(bucket)
      .createSignedUrl(filePath, 900);
    if (error) throw error;

    return res.json({ signedUrl: data.signedUrl, expiresIn: 900 });
  } catch (err) {
    console.error('Get view URL error:', err);
    return res.status(500).json({ message: err.message });
  }
};

export const deleteMediaFile = async (req, res) => {
  try {
    const { bucket, path: filePath } = req.body || {};
    const shopId = req.user?.shopId?.toString();

    if (!shopId) {
      return res.status(401).json({ message: 'Unauthorized' });
    }

    const targetBucket = bucket || 'maap-images';
    if (!ALLOWED_BUCKETS.has(targetBucket)) {
      return res.status(400).json({ message: 'Invalid or unauthorized bucket' });
    }

    if (!filePath || !filePath.startsWith(`${shopId}/`)) {
      return res.status(403).json({ message: 'Forbidden: cannot delete files belonging to other shops' });
    }

    const { error } = await supabaseAdmin.storage
      .from(targetBucket)
      .remove([filePath]);
    if (error) throw error;

    return res.json({ message: 'Media file deleted successfully' });
  } catch (err) {
    console.error('Delete media error:', err);
    return res.status(500).json({ message: err.message });
  }
};

export default {
  getUploadUrl,
  getViewUrl,
  deleteMediaFile,
  validateMimeType,
  getOwnedPath,
  validateUploadRequest,
  ALLOWED_BUCKETS,
  ALLOWED_ENTITY_FOLDERS,
  ALLOWED_MIME_TYPES,
  MAX_FILE_SIZE_BYTES,
};
