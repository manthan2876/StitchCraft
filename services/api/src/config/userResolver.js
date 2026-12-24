import User from '../models/User.js';
import Shop from '../models/Shop.js';

export const findUserBySupabaseId = (supabaseId) =>
  User.findOne({ supabaseId }).select('-password');

export const createOwnerProfileForSupabaseUser = async (supabaseUser) => {
  const name = supabaseUser.user_metadata?.name || 'Shop Owner';
  const shopName =
    supabaseUser.user_metadata?.shopName || `${name}'s Shop`;
  const phone = supabaseUser.user_metadata?.phone || '';
  const address = supabaseUser.user_metadata?.address || '';

  const user = new User({
    name,
    email: String(supabaseUser.email || '').toLowerCase(),
    role: 'owner',
    supabaseId: supabaseUser.id,
  });
  await user.save();

  const shop = new Shop({ shopName, ownerId: user._id, phone, address });
  await shop.save();

  user.shopId = shop._id;
  await user.save();
  return user;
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
