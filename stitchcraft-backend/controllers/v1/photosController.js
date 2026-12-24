import { createPerUserClient } from '../../config/supabase.js';
import { supabase } from '../../config/supabase.js';
import { sendJsonError } from '../../config/apiError.js';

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
    .maybeSingle();
  if (photo.error) throw new Error(photo.error.message);
  if (!photo.data) {
    return res.status(404).json({ error: { code: 'PHOTO_NOT_FOUND', message: 'Photo not found', details: [], requestId: req.requestId } });
  }

  const { data, error } = await supabase.storage.from(PHOTO_BUCKET).createSignedUrl(photo.data.storage_path, 900);
  if (error) throw new Error(error.message);
  return res.json({ data: { signedUrl: data.signedUrl, expiresIn: 900, kind: photo.data.kind }, requestId: req.requestId });
};

export const deletePhoto = async (req, res) => {
  const client = createPerUserClient(req.supabaseToken);
  const { id } = req.params;
  const shop = await getShop(client);

  const photo = await client
    .from('garment_photos')
    .select('storage_path')
    .eq('id', id)
    .eq('shop_id', shop.id)
    .maybeSingle();
  if (photo.error) throw new Error(photo.error.message);
  if (!photo.data) {
    return res.status(404).json({ error: { code: 'PHOTO_NOT_FOUND', message: 'Photo not found', details: [], requestId: req.requestId } });
  }

  const { error } = await supabase.storage.from(PHOTO_BUCKET).remove([photo.data.storage_path]);
  if (error) throw new Error(error.message);

  await client.from('garment_photos').delete().eq('id', id).eq('shop_id', shop.id);
  return res.json({ data: { message: 'Photo removed' }, requestId: req.requestId });
};

export default { getPhotoUrl, deletePhoto };
