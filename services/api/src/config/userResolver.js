import { supabase } from './supabase.js';

export const findShopByOwnerId = async (supabaseId) => {
  if (!supabaseId) return null;

  const { data: shop, error } = await supabase
    .from('shops')
    .select('*')
    .eq('owner_id', supabaseId)
    .maybeSingle();

  if (error) throw error;
  if (!shop) return null;

  return {
    id: supabaseId,
    supabaseId,
    name: shop.owner_name || shop.name,
    language: shop.language || 'gu',
    shopId: shop.id,
    purgeAfterAt: shop.purge_after_at || null,
    shop,
  };
};

export const findUserBySupabaseId = findShopByOwnerId;

export default {
  findShopByOwnerId,
  findUserBySupabaseId,
};
