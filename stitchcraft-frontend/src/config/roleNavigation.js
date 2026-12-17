export const ROLE = {
  OWNER: 'owner',
  MANAGER: 'manager',
  STAFF: 'staff',
  KARIGAR: 'karigar',
  TAILOR: 'tailor',
};

export const normalizeRole = (role) => String(role || '').toLowerCase();

export const canAccessPath = (role, pathname) => {
  const normalized = normalizeRole(role);
  if (!normalized) return false;

  if (normalized === ROLE.OWNER) return true;

  if (normalized === ROLE.MANAGER) {
    return !pathname.startsWith('/profile/delete') &&
      !pathname.startsWith('/account');
  }

  if (normalized === ROLE.KARIGAR || normalized === ROLE.TAILOR) {
    return pathname === '/dashboard' ||
      pathname === '/profile' ||
      pathname === '/orders' ||
      pathname.startsWith('/orders/');
  }

  if (normalized === ROLE.STAFF) {
    return pathname === '/dashboard' ||
      pathname === '/profile' ||
      pathname === '/customers' ||
      pathname.startsWith('/customers/') ||
      pathname === '/orders' ||
      pathname.startsWith('/orders/') ||
      pathname === '/new-order' ||
      pathname === '/deliveries' ||
      pathname === '/payments' ||
      pathname === '/inventory' ||
      pathname === '/invoices' ||
      pathname.startsWith('/invoices/') ||
      pathname === '/notifications';
  }

  return false;
};
