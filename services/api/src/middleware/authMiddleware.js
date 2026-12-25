import { supabaseAuthAdmin } from '../config/supabase.js';
import { findUserBySupabaseId } from '../config/userResolver.js';
import { ROLE_PERMISSIONS } from '../config/permissions.js';

/**
 * Authentication middleware
 * Verifies JWT token from Authorization header and attaches the user and active shop context.
 * Tenant boundary is derived from the caller's shop only; X-Shop-Id is ignored.
 * Supports existing roles during transition; one owner per shop is the target state.
 */
export const protect = async (req, res, next) => {
  let token;

  if (
    req.headers.authorization &&
    req.headers.authorization.startsWith('Bearer')
  ) {
    try {
      // Get token from header
      token = req.headers.authorization.split(' ')[1];

      // Get user profile from Supabase Auth using the access token
      const { data: { user: supabaseUser }, error } = await supabaseAuthAdmin.auth.getUser(token);

      if (error || !supabaseUser) {
        return res.status(401).json({ message: 'Not authorized, Supabase token failed: ' + (error?.message || 'Invalid user') });
      }

      // Resolve the application profile by Supabase user ID only. Email is never
      // used as a linking key because it can be reassigned or unverified.
      const user = await findUserBySupabaseId(supabaseUser.id);

      if (!user) {
        // Allow a verified Supabase Auth user to fetch/bootstrap their own profile
        // so first-time logins and pre-v2 accounts are never stuck in a 401 loop.
        if (req.path === '/me/bootstrap' || req.path === '/me') {
          req.supabaseToken = token;
          req.supabaseUser = supabaseUser;
          req.user = {
            _id: supabaseUser.id,
            id: supabaseUser.id,
            supabaseId: supabaseUser.id,
            email: supabaseUser.email,
            name: supabaseUser.user_metadata?.name || supabaseUser.email?.split('@')[0] || 'Shop Owner',
            role: 'owner',
            status: 'active',
            isActive: true,
            shopId: null,
          };
          return next();
        }
        return res.status(401).json({ message: 'User profile not found in application database' });
      }

      if (user.status === 'deleting') {
        return res.status(401).json({ message: 'Not authorized, account scheduled for deletion' });
      }

      if (user.isActive === false || user.status === 'revoked' || user.status === 'inactive') {
        return res.status(401).json({ message: 'Not authorized, user membership is inactive or has been revoked' });
      }

      // Tenant boundary is derived from the caller's shop only. X-Shop-Id and
      // client-supplied shop switching are intentionally ignored (closes F1/F2).
      if (user.shopId) {
        req.shopId = typeof user.shopId === 'object' ? (user.shopId._id || user.shopId.id) : user.shopId;
      }

      req.supabaseToken = token;
      req.supabaseUser = supabaseUser;
      req.user = user;
      next();
    } catch (error) {
      console.error('Auth middleware error:', error?.message || 'Unknown error');
      res.status(401).json({ message: 'Not authorized, token validation failed' });
    }
  }

  if (!token) {
    res.status(401).json({ message: 'Not authorized, no token provided' });
  }
};

/**
 * Authorization middleware
 * Enforces role-based permissions according to route specification.
 * Supports multi-role access (e.g. authorize('owner', 'manager')).
 */
export const authorize = (...roles) => (req, res, next) => {
  if (!req.user) {
    return res.status(401).json({ message: 'Not authorized, no authenticated user' });
  }

  const userRole = (req.user.role || 'staff').toLowerCase();
  const allowedRoles = roles.map((r) => String(r).toLowerCase());

  if (allowedRoles.length > 0 && !allowedRoles.includes(userRole)) {
    return res.status(403).json({
      message: `Forbidden: role '${userRole}' is not authorized. Required: [${roles.join(', ')}].`,
    });
  }

  next();
};

/**
 * Permission-based Authorization Middleware (Phase 4, 8.1)
 * Enforces that user's role has ALL required permissions.
 * Owner role with '*' is universally granted access.
 */
export const requirePermission = (...permissions) => (req, res, next) => {
  if (!req.user) {
    return res.status(401).json({ message: 'Not authorized, no authenticated user' });
  }

  if (req.user.isActive === false || req.user.status === 'revoked' || req.user.status === 'inactive' || req.user.status === 'deleting') {
    return res.status(403).json({
      message: 'Forbidden: your membership in this shop is inactive or has been revoked.',
    });
  }

  const role = (req.user.role || 'staff').toLowerCase();
  const userPermissions = ROLE_PERMISSIONS[role] || [];

  if (userPermissions.includes('*')) {
    return next();
  }

  const missingPermissions = permissions.filter((perm) => !userPermissions.includes(perm));
  if (missingPermissions.length > 0) {
    return res.status(403).json({
      message: `Forbidden: role '${role}' lacks required permission [${missingPermissions.join(', ')}].`,
    });
  }

  next();
};

/**
 * Disjunctive Permission-based Authorization Middleware (Phase 4, 8.1)
 * Enforces that user's role has AT LEAST ONE of the required permissions.
 */
export const requireAnyPermission = (...permissions) => (req, res, next) => {
  if (!req.user) {
    return res.status(401).json({ message: 'Not authorized, no authenticated user' });
  }

  if (req.user.isActive === false || req.user.status === 'revoked' || req.user.status === 'inactive' || req.user.status === 'deleting') {
    return res.status(403).json({
      message: 'Forbidden: your membership in this shop is inactive or has been revoked.',
    });
  }

  const role = (req.user.role || 'staff').toLowerCase();
  const userPermissions = ROLE_PERMISSIONS[role] || [];

  if (userPermissions.includes('*')) {
    return next();
  }

  const hasAny = permissions.some((perm) => userPermissions.includes(perm));
  if (!hasAny) {
    return res.status(403).json({
      message: `Forbidden: role '${role}' lacks required permissions [${permissions.join(' or ')}].`,
    });
  }

  next();
};
