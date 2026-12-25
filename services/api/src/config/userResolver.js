import { supabase } from './supabase.js';

export const findUserBySupabaseId = async (supabaseId) => {
  if (!supabaseId) return null;

  const { data: profile, error: profileError } = await supabase
    .from('profiles')
    .select('id, display_name, language')
    .eq('id', supabaseId)
    .maybeSingle();

  if (profileError) throw profileError;
  if (!profile) return null;

  const { data: shop, error: shopError } = await supabase
    .from('shops')
    .select('id, name, phone, address, upi_id, daily_capacity')
    .eq('owner_id', supabaseId)
    .limit(1)
    .maybeSingle();

  if (shopError) throw shopError;

  return {
    _id: profile.id,
    id: profile.id,
    supabaseId: profile.id,
    name: profile.display_name,
    language: profile.language,
    role: 'owner',
    status: 'active',
    isActive: true,
    shopId: shop?.id || null,
    shop: shop || null,
  };
};

export const createOwnerProfileForSupabaseUser = async (supabaseUser) => {
  const name = supabaseUser.user_metadata?.name || 'Shop Owner';
  const shopName =
    supabaseUser.user_metadata?.shopName || `${name}'s Shop`;
  const phone = supabaseUser.user_metadata?.phone || null;
  const address = supabaseUser.user_metadata?.address || null;

  const { data: profile, error: profileError } = await supabase
    .from('profiles')
    .upsert(
      {
        id: supabaseUser.id,
        display_name: name,
        language: supabaseUser.user_metadata?.language || 'gu',
      },
      { onConflict: 'id' },
    )
    .select()
    .single();

  if (profileError) throw profileError;

  const { data: shop, error: shopError } = await supabase
    .from('shops')
    .insert({
      owner_id: supabaseUser.id,
      name: shopName,
      phone,
      address,
    })
    .select()
    .single();

  if (shopError) throw shopError;

  return {
    _id: profile.id,
    id: profile.id,
    supabaseId: profile.id,
    name: profile.display_name,
    language: profile.language,
    role: 'owner',
    status: 'active',
    isActive: true,
    shopId: shop.id,
    shop,
  };
};

export const resolveUserFromSupabaseUser = async (supabaseUser, { autoCreate = false } = {}) => {
  if (!supabaseUser?.id) return null;

  const user = await findUserBySupabaseId(supabaseUser.id);
  if (user) return user;

  if (!autoCreate) return null;
  return createOwnerProfileForSupabaseUser(supabaseUser);
};

export default {
  findUserBySupabaseId,
  createOwnerProfileForSupabaseUser,
  resolveUserFromSupabaseUser,
};
