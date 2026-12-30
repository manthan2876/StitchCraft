import { useAuth } from '../../hooks/useAuth';
import { useNavigate } from 'react-router-dom';
import {
  MdSearch, MdMenu, MdWbSunny, MdNightsStay,
  MdNotifications, MdDrafts, MdInfo,
  MdReceipt, MdLocalShipping, MdPerson
} from 'react-icons/md';
import { useLanguage } from '../../context/LanguageContext';
import Dropdown from '../common/Dropdown';
import { useTheme } from '../../context/ThemeContext';
import { useState, useEffect } from 'react';
import { getSignedUrl } from '../../services/storage';
import { api } from '../../services/api';
import { formatOrderCode, unwrapData } from '../../utils/v3Formatters';
import { formatDate } from '../../utils/formatters';

export const Topbar = ({ pageTitle = 'Dashboard', onMenuToggle }) => {
  const { user } = useAuth();
  const { theme, toggleTheme } = useTheme();
  const { language, changeLanguage, t } = useLanguage();
  const navigate = useNavigate();
  // null = no real avatar, string = signed URL
  const [avatarUrl, setAvatarUrl] = useState(null);
  const [imageError, setImageError] = useState(false);
  const [isMobile, setIsMobile] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [searchResults, setSearchResults] = useState([]);
  const [searchLoading, setSearchLoading] = useState(false);
  const [searchError, setSearchError] = useState('');
  const [searchSubmitted, setSearchSubmitted] = useState(false);

  useEffect(() => {
    const handleResize = () => setIsMobile(window.innerWidth < 640);
    handleResize();
    window.addEventListener('resize', handleResize);
    return () => window.removeEventListener('resize', handleResize);
  }, []);

  useEffect(() => {
    setImageError(false);
    const loadAvatar = async () => {
      // Only fetch signed URL for real uploaded photos (not the default placeholder)
      if (user?.avatar && user.avatar !== 'profile.png' && !user.avatar.startsWith('http') === false) {
        // already a full URL
        setAvatarUrl(user.avatar);
      } else if (user?.avatar && user.avatar !== 'profile.png') {
        const url = await getSignedUrl('profile-images', user.avatar);
        setAvatarUrl(url || null);
      } else {
        setAvatarUrl(null); // show initials
      }
    };
    loadAvatar();
  }, [user]);

  // Notifications state and functions
  const [notifications, setNotifications] = useState([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [showDropdown, setShowDropdown] = useState(false);
  const [loadingNotifications, setLoadingNotifications] = useState(false);
  const [notificationError, setNotificationError] = useState('');

  const fetchNotifications = async () => {
    setLoadingNotifications(false);
    setNotificationError('');
    setNotifications([]);
    setUnreadCount(0);
  };

  useEffect(() => {
    fetchNotifications();
  }, []);

  useEffect(() => {
    if (!showDropdown) return;
    const handleDocumentClick = (e) => {
      const dropdownEl = document.getElementById('notification-dropdown-container');
      if (dropdownEl && !dropdownEl.contains(e.target)) {
        setShowDropdown(false);
      }
    };
    document.addEventListener('click', handleDocumentClick);
    return () => document.removeEventListener('click', handleDocumentClick);
  }, [showDropdown]);

  const handleMarkAllRead = async (e) => {
    e.stopPropagation();
    setNotifications([]);
    setUnreadCount(0);
  };

  const handleMarkSingleRead = async (id, e) => {
    e.stopPropagation();
    setNotifications(prev =>
      prev.map(n => n._id === id ? { ...n, read: true } : n)
    );
    setUnreadCount(prev => Math.max(0, prev - 1));
  };

  const getNotificationIcon = (message) => {
    const msg = message.toLowerCase();
    if (msg.includes('payment') || msg.includes('₹')) {
      return <MdReceipt className="w-4 h-4 text-color-accent-emerald animate-pulse" />;
    } else if (msg.includes('deliver')) {
      return <MdLocalShipping className="w-4 h-4 text-color-accent-blue" />;
    } else if (msg.includes('customer') || msg.includes('profile')) {
      return <MdPerson className="w-4 h-4 text-color-accent-pink" />;
    }
    return <MdInfo className="w-4 h-4 text-color-accent-purple" />;
  };

  const getRelativeTime = (dateString) => {
    if (!dateString) return '';
    const date = new Date(dateString);
    const now = new Date();
    const diffMs = now - date;
    const diffSec = Math.floor(diffMs / 1000);
    const diffMin = Math.floor(diffSec / 60);
    const diffHr = Math.floor(diffMin / 60);
    const diffDay = Math.floor(diffHr / 24);

    if (diffSec < 60) return 'Just now';
    if (diffMin < 60) return `${diffMin}m ago`;
    if (diffHr < 24) return `${diffHr}h ago`;
    if (diffDay === 1) return 'Yesterday';
    return formatDate(dateString);
  };

  const clearSearch = () => {
    setSearchQuery('');
    setSearchResults([]);
    setSearchError('');
    setSearchSubmitted(false);
  };

  const submitSearch = async (event) => {
    event?.preventDefault();
    const query = searchQuery.trim();
    if (query.length < 2) {
      setSearchResults([]);
      setSearchError('Enter at least 2 characters.');
      setSearchSubmitted(true);
      return;
    }

    setSearchLoading(true);
    setSearchError('');
    setSearchSubmitted(true);
    try {
      const [householdsRes, customersRes, ordersRes] = await Promise.all([
        api.get(`/households?q=${encodeURIComponent(query)}`).catch(() => ({ data: { households: [] } })),
        api.get(`/customers?q=${encodeURIComponent(query)}`),
        api.get('/orders'),
      ]);
      const households = unwrapData(householdsRes)?.households || [];
      const customers = unwrapData(customersRes)?.customers || [];
      const orders = unwrapData(ordersRes)?.orders || [];
      const customerById = new Map(customers.map((c) => [c.id, c]));
      const orderMatches = (Array.isArray(orders) ? orders : []).filter((order) => {
        const orderCode = order.order_code || formatOrderCode(order.order_no);
        const customerName = customerById.get(order.customer_id)?.name || '';
        const haystack = [orderCode, order.notes, customerName]
          .filter(Boolean)
          .join(' ')
          .toLowerCase();
        return haystack.includes(query.toLowerCase());
      });
      const results = [
        ...(Array.isArray(households) ? households : []).slice(0, 4).map((family) => ({
          id: `family-${family.id}`,
          label: family.family_name,
          detail: family.area ? `Family • ${family.area}` : 'Family',
          path: `/families/${family.id}`,
        })),
        ...(Array.isArray(customers) ? customers : []).slice(0, 4).map((customer) => ({
          id: customer.id,
          label: customer.name,
          detail: 'Customer',
          path: `/customers/${customer.id}`,
        })),
        ...orderMatches.slice(0, 4).map((order) => ({
          id: order.id,
          label: order.order_code || formatOrderCode(order.order_no),
          detail: customerById.get(order.customer_id)?.name || 'Order',
          path: `/orders/${order.id}`,
        })),
      ];
      setSearchResults(results);
    } catch {
      setSearchResults([]);
      setSearchError(!navigator.onLine
        ? 'Search unavailable while offline.'
        : 'Search could not be completed. Please retry.');
    } finally {
      setSearchLoading(false);
    }
  };

  return (
    <div className="h-[80px] px-4 sm:px-8 border-b border-border-subtle flex items-center justify-between bg-bg-secondary select-none print-hidden-element">
      {/* Title & Mobile Toggle */}
      <div className="flex items-center">
        <button
          onClick={onMenuToggle}
          className="lg:hidden p-2 rounded-lg topbar-icon-btn hover:bg-bg-hover border border-border-subtle text-text-muted hover:text-text-main transition-all cursor-pointer mr-3"
          title="Toggle Navigation"
        >
          <MdMenu className="w-5 h-5" />
        </button>
        <h2 className="text-sm sm:text-xl font-bold text-text-main tracking-wide truncate max-w-[100px] sm:max-w-none">{pageTitle}</h2>
      </div>

      {/* Center Search bar */}
      <div className="hidden sm:block w-full max-w-[200px] md:max-w-[380px] mx-4 relative">
        <form onSubmit={submitSearch} noValidate role="search">
          <label htmlFor="global-record-search" className="sr-only">Search customers and orders</label>
          <input
            id="global-record-search"
            type="search"
            value={searchQuery}
            onChange={(event) => setSearchQuery(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Escape') clearSearch();
            }}
            placeholder={t('searchPlaceholder')}
            className="w-full bg-bg-input border border-border-subtle text-xs sm:text-sm rounded-lg px-4 py-2.5 pl-11 pr-9 text-text-main placeholder:text-text-muted/50 outline-none focus:border-color-accent-purple transition-all duration-200"
          />
          <MdSearch className="w-4 h-4 sm:w-5 sm:h-5 text-text-muted absolute left-4 top-1/2 transform -translate-y-1/2" />
          {searchQuery && (
            <button
              type="button"
              onClick={clearSearch}
              aria-label="Clear search"
              className="absolute right-3 top-1/2 -translate-y-1/2 text-text-muted hover:text-text-main"
            >
              <span aria-hidden="true">×</span>
            </button>
          )}
        </form>
        {(searchSubmitted || searchLoading) && (
          <div className="absolute left-0 right-0 top-[calc(100%+8px)] z-50 rounded-xl border border-border-medium bg-bg-modal shadow-2xl p-2">
            {searchLoading ? (
              <p className="px-3 py-4 text-xs text-text-muted text-center">{t('searchingCustomersOrders')}</p>
            ) : searchError ? (
              <p role="alert" className="px-3 py-4 text-xs text-color-accent-pink text-center">{searchError}</p>
            ) : searchResults.length === 0 ? (
              <p className="px-3 py-4 text-xs text-text-muted text-center">No matching customers or orders.</p>
            ) : (
              <>
                <p className="px-3 pt-1 pb-2 text-[9px] uppercase tracking-wider font-bold text-text-muted">Customers & orders</p>
                {searchResults.map((result) => (
                  <button
                    key={`${result.detail}-${result.id}`}
                    type="button"
                    onClick={() => { clearSearch(); navigate(result.path); }}
                    className="w-full text-left px-3 py-2 rounded-lg hover:bg-bg-hover flex items-center justify-between gap-3"
                  >
                    <span className="text-xs font-bold text-text-main truncate">{result.label}</span>
                    <span className="text-[9px] text-text-muted shrink-0">{result.detail}</span>
                  </button>
                ))}
              </>
            )}
          </div>
        )}
      </div>

      {/* Right widgets */}
      <div className="flex items-center gap-1.5 sm:gap-6">
        {/* Language Switcher */}
        <Dropdown
          value={language}
          onChange={changeLanguage}
          size="sm"
          align="right"
          ariaLabel="Language"
          minMenuWidth={145}
          triggerClassName="!bg-bg-primary !border-border-subtle !rounded-xl !font-bold shadow-sm"
          options={[
            { value: 'en', label: isMobile ? 'EN' : 'English (EN)' },
            { value: 'gu', label: isMobile ? 'GU' : 'ગુજરાતી (GU)' },
            { value: 'hi', label: isMobile ? 'HI' : 'हिन्दी (HI)' },
          ]}
        />

        {/* Theme Toggle Button */}
        <button
          onClick={toggleTheme}
          className="w-9 h-9 rounded-xl hover:bg-bg-hover flex items-center justify-center border border-border-subtle text-text-muted hover:text-text-main transition-all cursor-pointer bg-bg-primary shadow-sm"
          title={`Switch to ${theme === 'light' ? 'Dark' : 'Light'} Mode`}
        >
          {theme === 'light' ? (
            <MdWbSunny className="w-5 h-5 text-amber-500" />
          ) : (
            <MdNightsStay className="w-5 h-5 text-purple-400" />
          )}
        </button>

        {/* Divider */}
        <div className="h-6 sm:h-8 w-[1px] bg-border-subtle" />

        {/* Profile info - clickable */}
        <button
          onClick={() => navigate('/profile')}
          className="flex items-center gap-2 sm:gap-3 group cursor-pointer text-left"
          title="View Profile"
        >
          <div className="text-right hidden sm:block">
            <h4 className="text-xs sm:text-sm font-bold text-text-main group-hover:text-color-accent-purple transition-colors">
              {user?.name || 'Masterji Ramesh'}
            </h4>
            <span className="text-[10px] sm:text-xs font-semibold text-text-muted capitalize">
              {user?.role?.toLowerCase() === 'owner' ? t('roleOwner') : (user?.role || t('roleOwner'))}
            </span>
          </div>

          <div className="w-9 h-9 sm:w-11 sm:h-11 rounded-full overflow-hidden border-2 border-border-medium group-hover:border-color-accent-purple/60 bg-color-accent-purple flex items-center justify-center shadow-md transition-all">
            {avatarUrl && !imageError ? (
              <img
                src={avatarUrl}
                alt="Profile"
                className="w-full h-full object-cover"
                onError={() => setImageError(true)}
              />
            ) : (
              <span className="text-xs font-black text-white-forced select-none">
                {(user?.name || 'MR').split(' ').map(n => n[0]).join('').substring(0, 2).toUpperCase()}
              </span>
            )}
          </div>
        </button>
      </div>
    </div>
  );
};

export default Topbar;
