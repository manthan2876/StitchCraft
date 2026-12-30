import { supabaseAuthAdmin } from '../config/supabase.js';
import { findShopByOwnerId } from '../config/userResolver.js';

/**
 * Pure v3 authentication middleware.
 * Verifies Supabase JWT and attaches the caller's single shop context.
 */
export const protect = async (req, res, next) => {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return res.status(401).json({ message: 'Not authorized, no token provided' });
  }

  const token = authHeader.split(' ')[1];
  try {
    const { data: { user: supabaseUser }, error } = await supabaseAuthAdmin.auth.getUser(token);
    if (error || !supabaseUser) {
      return res.status(401).json({ message: 'Not authorized, token failed: ' + (error?.message || 'Invalid user') });
    }

    const user = await findShopByOwnerId(supabaseUser.id);
    req.supabaseToken = token;
    req.supabaseUser = supabaseUser;

    if (!user) {
      if (req.path === '/me/bootstrap' || req.path === '/me') {
        req.user = {
          id: supabaseUser.id,
          supabaseId: supabaseUser.id,
          email: supabaseUser.email || null,
          name: supabaseUser.user_metadata?.name || 'Shop Owner',
          shopId: null,
          shop: null,
        };
        return next();
      }
      return res.status(404).json({
        error: { code: 'NO_SHOP', message: 'Complete shop setup before continuing', details: [] },
      });
    }

    req.shopId = user.shopId;
    req.user = {
      ...user,
      email: supabaseUser.email || null,
    };
    return next();
  } catch (error) {
    console.error('Auth middleware error:', error?.message || 'Unknown error');
    return res.status(401).json({ message: 'Not authorized, token validation failed' });
  }
};
